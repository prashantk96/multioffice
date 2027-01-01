import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import '../../../core/processing/image_engine.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

class _ScannedPage {
  final Uint8List originalBytes;
  Uint8List processedBytes;
  List<NormalizedPoint> corners;
  bool autoDetected;
  double detectedAreaRatio;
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
        autoDetected = false,
        detectedAreaRatio = 1.0,
        filter = DocumentFilter.autoEnhance,
        brightness = 0.0,
        contrast = 1.0,
        rotateTurns = 0;
}

/// Offline Document Scanner with native Camera capture, automatic document
/// edge detection & perspective auto-crop, interactive 4-corner adjustment,
/// 7 enhancement filters, brightness/contrast tuning, multi-page reordering,
/// retake, and PDF/JPG export.
class DocumentScannerView extends StatefulWidget {
  const DocumentScannerView({super.key});

  @override
  State<DocumentScannerView> createState() => _DocumentScannerViewState();
}

class _DocumentScannerViewState extends State<DocumentScannerView> {
  final _filesCtrl = Get.find<FileManagerController>();
  final _picker = ImagePicker();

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
  bool _autoCropEnabled = true;
  bool _cropMode = false;
  bool _busy = false;
  String? _statusNote;

  bool get _supportsCamera =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  _ScannedPage? get _active =>
      _pages.isEmpty ? null : _pages[_activeIndex.clamp(0, _pages.length - 1)];

  Future<void> _captureFromCamera({bool replaceActive = false}) async {
    try {
      final shot = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 92,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (shot == null) return;
      final bytes = await shot.readAsBytes();
      await _ingestBytes(bytes, replaceActive: replaceActive);
    } catch (e) {
      Get.snackbar(
        'Camera Unavailable',
        'Could not open camera on this device ($e). Use Gallery / Files instead.',
      );
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final picked = await _picker.pickMultiImage(imageQuality: 92, maxWidth: 2400);
      if (picked.isEmpty) return;
      for (final xf in picked) {
        await _ingestBytes(await xf.readAsBytes());
      }
    } catch (_) {
      await _importFiles();
    }
  }

  Future<void> _importFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      dialogTitle: 'Import Document Pages',
    );
    if (files.isEmpty) return;
    for (final pf in files) {
      await _ingestBytes(await pf.readAsBytes());
    }
  }

  Future<void> _ingestBytes(Uint8List bytes, {bool replaceActive = false}) async {
    setState(() {
      _busy = true;
      _statusNote = _autoCropEnabled
          ? 'Detecting document edges…'
          : 'Enhancing document…';
    });
    try {
      final page = _ScannedPage(originalBytes: bytes);
      if (_autoCropEnabled) {
        final detection = await ImageEngine.detectDocumentCorners(bytes);
        page.corners = detection.corners;
        page.autoDetected = detection.detected;
        page.detectedAreaRatio = detection.areaRatio;
      }

      final enhanced = await ImageEngine.enhanceDocument(
        DocumentEnhanceRequest(
          bytes: bytes,
          corners: page.corners,
          filter: page.filter,
        ),
      );
      page.processedBytes = enhanced.bytes;

      setState(() {
        if (replaceActive && _pages.isNotEmpty) {
          _pages[_activeIndex] = page;
        } else {
          _pages.add(page);
          _activeIndex = _pages.length - 1;
        }
        _cropMode = false;
        _statusNote = page.autoDetected
            ? 'Auto-detected & cropped (${(page.detectedAreaRatio * 100).round()}% area)'
            : 'Full frame kept — tap Crop to adjust corners manually';
      });
    } catch (e) {
      Get.snackbar('Processing error', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAutoDetectOnCurrent() async {
    final page = _active;
    if (page == null) return;
    setState(() {
      _busy = true;
      _statusNote = 'Detecting document edges…';
    });
    try {
      final detection =
          await ImageEngine.detectDocumentCorners(page.originalBytes);
      setState(() {
        page.corners = detection.corners;
        page.autoDetected = detection.detected;
        page.detectedAreaRatio = detection.areaRatio;
        _statusNote = detection.detected
            ? 'Detected document edges (${(detection.areaRatio * 100).round()}% area) — tap Apply Crop'
            : 'No clear page border found — drag corners manually';
      });
    } catch (e) {
      Get.snackbar('Auto-detect failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyCurrentEnhancement() async {
    final page = _active;
    if (page == null) return;
    setState(() {
      _busy = true;
      _statusNote = 'Applying perspective crop & filter…';
    });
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
        _statusNote = null;
      });
    } catch (e) {
      Get.snackbar('Enhancement failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _movePage(int delta) {
    final next = _activeIndex + delta;
    if (next < 0 || next >= _pages.length) return;
    setState(() {
      final item = _pages.removeAt(_activeIndex);
      _pages.insert(next, item);
      _activeIndex = next;
    });
  }

  Future<void> _exportPdf() async {
    if (_pages.isEmpty) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Scanned PDF',
    );
    if (!allowed || !mounted) return;
    setState(() => _busy = true);
    try {
      final pdfBytes = await PdfEngine.imagesToPdf(
        _pages.map((p) => p.processedBytes).toList(),
        pageFormat: PdfPageFormat.a4,
        margin: 12,
        addPageNumbers: _pages.length > 1,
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
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Scanned Image',
    );
    if (!allowed || !mounted) return;
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: page.processedBytes,
      filename:
          'Scan_${_mode}_p${_activeIndex + 1}_${DateTime.now().millisecondsSinceEpoch}.jpg',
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
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Document Scanner'),
        actions: [
          LabeledToolButton(
            icon: Icons.camera_alt_rounded,
            label: 'Camera',
            onPressed: _captureFromCamera,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          ),
          LabeledToolButton(
            icon: Icons.photo_library_rounded,
            label: 'Gallery',
            onPressed: _pickFromGallery,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          ),
          if (_pages.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'pdf') _exportPdf();
                if (v == 'jpg') _exportJpg();
                if (v == 'files') _importFiles();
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
                const PopupMenuItem(
                  value: 'files',
                  child: Text('Import from Files'),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          // Mode strip + Auto-crop toggle
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    avatar: Icon(
                      Icons.auto_fix_high_rounded,
                      size: 16,
                      color: _autoCropEnabled ? scheme.primary : null,
                    ),
                    label: const Text('Auto-Crop'),
                    selected: _autoCropEnabled,
                    onSelected: (v) => setState(() => _autoCropEnabled = v),
                  ),
                ),
                ..._scanModes.map(
                  (m) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(m),
                      selected: _mode == m,
                      onSelected: (_) => setState(() => _mode = m),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_statusNote != null && page != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: (page.autoDetected ? Colors.green : scheme.primary)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    page.autoDetected
                        ? Icons.check_circle_rounded
                        : Icons.crop_free_rounded,
                    size: 15,
                    color: page.autoDetected ? Colors.green : scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _statusNote!,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: page == null
                ? SafeArea(
                    top: false,
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(28),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 78,
                                height: 78,
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer.withValues(alpha: 0.7),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.document_scanner_rounded,
                                  size: 38,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Scan Documents Offline',
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Capture directly with your camera or import photos. Office360 automatically detects paper edges, corrects perspective, and enhances text.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: scheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: 22),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _captureFromCamera,
                                  icon: const Icon(Icons.camera_alt_rounded),
                                  label: Text(
                                    _supportsCamera
                                        ? 'Scan with Camera'
                                        : 'Open Camera (Mobile)',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: _pickFromGallery,
                                  icon: const Icon(Icons.photo_library_rounded),
                                  label: const Text('Import from Gallery'),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: _importFiles,
                                icon: const Icon(Icons.folder_open_rounded, size: 18),
                                label: const Text('Pick Image Files'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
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
                                          ? scheme.primary
                                          : Colors.transparent,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.memory(
                                          _pages[i].processedBytes,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                      Positioned(
                                        right: 2,
                                        bottom: 2,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black54,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '${i + 1}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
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
                                  _cropMode ? 'Cancel Crop' : 'Crop / Edges',
                                ),
                                selected: _cropMode,
                                onSelected: (sel) =>
                                    setState(() => _cropMode = sel),
                              ),
                              if (_cropMode) ...[
                                const SizedBox(width: 8),
                                ActionChip(
                                  avatar: const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Auto-Detect'),
                                  onPressed: _runAutoDetectOnCurrent,
                                ),
                                const SizedBox(width: 8),
                                ActionChip(
                                  avatar: const Icon(
                                    Icons.fullscreen_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Full Frame'),
                                  onPressed: () => setState(() {
                                    page.corners =
                                        DocumentDetectResult.fullFrame.corners;
                                  }),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: _applyCurrentEnhancement,
                                  child: const Text('Apply Crop'),
                                ),
                              ],
                              const SizedBox(width: 8),
                              ActionChip(
                                avatar: const Icon(Icons.camera_alt_rounded, size: 16),
                                label: const Text('Retake'),
                                onPressed: () =>
                                    _captureFromCamera(replaceActive: true),
                              ),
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
                                avatar: const Icon(Icons.tune_rounded, size: 17),
                                label: const Text('Adjust'),
                                onPressed: () => _showAdjustSheet(page),
                              ),
                              if (_pages.length > 1) ...[
                                const SizedBox(width: 8),
                                ActionChip(
                                  avatar: const Icon(Icons.arrow_back_rounded, size: 16),
                                  label: const Text('Move Left'),
                                  onPressed: _activeIndex > 0
                                      ? () => _movePage(-1)
                                      : null,
                                ),
                                const SizedBox(width: 6),
                                ActionChip(
                                  avatar: const Icon(Icons.arrow_forward_rounded, size: 16),
                                  label: const Text('Move Right'),
                                  onPressed: _activeIndex < _pages.length - 1
                                      ? () => _movePage(1)
                                      : null,
                                ),
                              ],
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
                                    _statusNote = null;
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
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                          child: Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _captureFromCamera,
                                icon: const Icon(Icons.add_a_photo_rounded, size: 18),
                                label: const Text('Add'),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _busy ? null : _exportJpg,
                                  icon: const Icon(Icons.image_rounded, size: 18),
                                  label: const Text('JPG'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : _exportPdf,
                                  icon: const Icon(
                                    Icons.picture_as_pdf_rounded,
                                    size: 18,
                                  ),
                                  label: Text('PDF (${_pages.length})'),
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
            var bestDist = 48.0;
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

    // Dim outside area subtly to highlight detected document boundary.
    final dimPath = Path()
      ..addRect(Offset.zero & size)
      ..addPath(path, Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      dimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.42),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8,
    );

    for (final pt in pts) {
      canvas.drawCircle(pt, 14, Paint()..color = Colors.white);
      canvas.drawCircle(pt, 10, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _QuadOverlayPainter oldDelegate) => true;
}
