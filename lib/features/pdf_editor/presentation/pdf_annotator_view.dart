import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import '../../../core/constants/office_fonts.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/pdf_editor_engine.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import 'pdf_editor_dialogs.dart';

enum _EditorTool {
  select,
  draw,
  highlight,
  shape,
  redact,
}

/// Full-featured Visual PDF Editor Studio:
/// - Add new pages (Blank, Lined, Grid, Dotted; A4, Letter, Legal, Landscape)
/// - Insert & resize images (Gallery, Camera, File) and handwritten signatures
/// - Add/edit styled text boxes (30+ bundled & custom fonts, bold/italic, colors, highlight/white-out)
/// - Real PDF content-stream Text Extraction & Find/Replace
/// - Freehand pen drawing, semi-transparent highlighter markers
/// - Shapes (Rectangle, Highlight Box, Circle, Line, Arrow)
/// - Permanent blackout redaction (burned out on export)
/// - Stamps & sticky comment notes
/// - Per-page rotation, reorder, duplicate, delete, watermark & page numbers
/// - Full Undo/Redo and live PDF page rendering via `printing`
class PdfAnnotatorView extends StatefulWidget {
  const PdfAnnotatorView({super.key});

  @override
  State<PdfAnnotatorView> createState() => _PdfAnnotatorViewState();
}

class _PdfAnnotatorViewState extends State<PdfAnnotatorView> {
  final _filesCtrl = Get.find<FileManagerController>();
  final _imagePicker = ImagePicker();

  String _fileName = 'Untitled.pdf';
  Uint8List? _sourcePdfBytes;
  final Map<int, Uint8List> _rasterCache = {};
  final Set<int> _rasterizing = {};

  List<PdfEditorPage> _pages = [];
  int _currentPageIdx = 0;

  // Tool state
  _EditorTool _tool = _EditorTool.select;
  String? _selectedElementId;
  int _activeColorHex = 0xFF1D4ED8;
  double _strokeWidth = 3.0;
  PdfShapeKind _activeShapeKind = PdfShapeKind.rect;

  // Live drawing state
  List<PdfDrawPoint>? _activeStroke;
  Offset? _shapeDragStart;
  Offset? _shapeDragCurrent;

  // Global document overlays
  String _watermarkText = '';
  bool _addPageNumbers = false;

  // Undo / Redo stacks (deep snapshots of _pages)
  final List<List<PdfEditorPage>> _undoStack = [];
  final List<List<PdfEditorPage>> _redoStack = [];
  bool _busy = false;

  PdfEditorPage? get _activePage =>
      (_pages.isNotEmpty && _currentPageIdx >= 0 && _currentPageIdx < _pages.length)
          ? _pages[_currentPageIdx]
          : null;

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
      Get.snackbar(
        'Encrypted PDF',
        'Unlock this PDF before editing.',
      );
      return;
    }
    setState(() {
      _fileName = name;
      _sourcePdfBytes = bytes;
      _rasterCache.clear();
      _rasterizing.clear();
      _pages = List.generate(
        info.pageCount,
        (i) => PdfEditorPage(sourceIndex: i),
      );
      _currentPageIdx = 0;
      _selectedElementId = null;
      _undoStack.clear();
      _redoStack.clear();
    });
    _ensurePageRasterized(0);
  }

  void _createNewBlankPdf() {
    setState(() {
      _fileName = 'New_Document.pdf';
      _sourcePdfBytes = null;
      _rasterCache.clear();
      _rasterizing.clear();
      _pages = [PdfEditorPage(sourceIndex: -1, template: PdfNewPageTemplate.blank)];
      _currentPageIdx = 0;
      _selectedElementId = null;
      _undoStack.clear();
      _redoStack.clear();
    });
  }

  Future<void> _ensurePageRasterized(int pageIndex) async {
    final src = _sourcePdfBytes;
    if (src == null || pageIndex < 0 || pageIndex >= _pages.length) return;
    final srcIdx = _pages[pageIndex].sourceIndex;
    if (srcIdx < 0 || _rasterCache.containsKey(srcIdx) || _rasterizing.contains(srcIdx)) {
      return;
    }
    _rasterizing.add(srcIdx);
    try {
      final stream = Printing.raster(src, pages: [srcIdx], dpi: 130);
      await for (final page in stream) {
        final png = await page.toPng();
        if (mounted) {
          setState(() {
            _rasterCache[srcIdx] = png;
            final editorPage = _pages.where((p) => p.sourceIndex == srcIdx).firstOrNull;
            if (editorPage != null && page.width > 0 && page.height > 0) {
              // Keep real page aspect ratio mapped to A4 width scale.
              final ratio = page.height / page.width;
              editorPage.widthPt = 595.28;
              editorPage.heightPt = 595.28 * ratio;
            }
          });
        }
        break;
      }
    } catch (_) {
      // Non-fatal in headless test environments.
    } finally {
      _rasterizing.remove(srcIdx);
    }
  }

  void _pushUndoSnapshot() {
    _undoStack.add(_pages.map((p) => p.clone()).toList());
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_pages.map((p) => p.clone()).toList());
    setState(() {
      _pages = _undoStack.removeLast();
      _currentPageIdx = _currentPageIdx.clamp(0, math.max(0, _pages.length - 1));
      _selectedElementId = null;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_pages.map((p) => p.clone()).toList());
    setState(() {
      _pages = _redoStack.removeLast();
      _currentPageIdx = _currentPageIdx.clamp(0, math.max(0, _pages.length - 1));
      _selectedElementId = null;
    });
  }

  Future<void> _pickPdf() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      dialogTitle: 'Select PDF to Edit',
    );
    if (pf == null) return;
    try {
      _openBytes(pf.name, await pf.readAsBytes());
    } catch (e) {
      Get.snackbar('Invalid PDF', e.toString());
    }
  }

  Future<void> _addNewPage() async {
    final newPage = await PdfEditorDialogs.showAddPageDialog(context);
    if (newPage == null) return;
    _pushUndoSnapshot();
    setState(() {
      final insertAt = _pages.isEmpty ? 0 : _currentPageIdx + 1;
      _pages.insert(insertAt, newPage);
      _currentPageIdx = insertAt;
      _selectedElementId = null;
    });
  }

  Future<void> _addTextBox({bool whiteOutPreset = false}) async {
    final initial = whiteOutPreset
        ? PdfTextElement(
            id: 't_${DateTime.now().microsecondsSinceEpoch}',
            x: 0.14,
            y: 0.22,
            w: 0.45,
            h: 0.06,
            text: '',
            bgColorHex: 0xFFFFFFFF,
          )
        : null;
    final el = await PdfEditorDialogs.showTextEditor(context, existing: initial);
    final pg = _activePage;
    if (el == null || pg == null) return;
    _pushUndoSnapshot();
    setState(() {
      pg.elements.add(el);
      _selectedElementId = el.id;
      _tool = _EditorTool.select;
    });
  }

  Future<void> _editSelectedElement() async {
    final pg = _activePage;
    if (pg == null || _selectedElementId == null) return;
    final el = pg.elements.where((e) => e.id == _selectedElementId).firstOrNull;
    if (el == null) return;

    if (el is PdfTextElement) {
      final updated = await PdfEditorDialogs.showTextEditor(context, existing: el.clone());
      if (updated == null) return;
      _pushUndoSnapshot();
      setState(() {
        final idx = pg.elements.indexWhere((e) => e.id == el.id);
        if (idx >= 0) pg.elements[idx] = updated;
      });
    } else if (el is PdfNoteElement) {
      final updated = await PdfEditorDialogs.showNoteEditor(context, existing: el.clone());
      if (updated == null) return;
      _pushUndoSnapshot();
      setState(() {
        final idx = pg.elements.indexWhere((e) => e.id == el.id);
        if (idx >= 0) pg.elements[idx] = updated;
      });
    }
  }

  Future<void> _insertImageFlow() async {
    final pg = _activePage;
    if (pg == null) return;

    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Insert Image onto Page',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: const Text('Pick from Gallery'),
                onTap: () => Navigator.of(ctx).pop('gallery'),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded),
                title: const Text('Take Photo with Camera'),
                onTap: () => Navigator.of(ctx).pop('camera'),
              ),
              ListTile(
                leading: const Icon(Icons.upload_file_rounded),
                title: const Text('Choose Image File'),
                onTap: () => Navigator.of(ctx).pop('file'),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;

    Uint8List? bytes;
    try {
      if (source == 'gallery') {
        final x = await _imagePicker.pickImage(source: ImageSource.gallery, imageQuality: 92);
        if (x != null) bytes = await x.readAsBytes();
      } else if (source == 'camera') {
        final x = await _imagePicker.pickImage(source: ImageSource.camera, imageQuality: 92);
        if (x != null) bytes = await x.readAsBytes();
      } else {
        final pf = await FilePicker.pickFile(
          type: FileType.image,
          dialogTitle: 'Select Image to Insert',
        );
        if (pf != null) bytes = await pf.readAsBytes();
      }
    } catch (e) {
      Get.snackbar('Image Error', e.toString());
      return;
    }

    if (bytes == null || bytes.isEmpty) return;
    _pushUndoSnapshot();
    final el = PdfImageElement(
      id: 'img_${DateTime.now().microsecondsSinceEpoch}',
      x: 0.25,
      y: 0.25,
      w: 0.42,
      h: 0.22,
      bytes: bytes,
    );
    setState(() {
      pg.elements.add(el);
      _selectedElementId = el.id;
      _tool = _EditorTool.select;
    });
  }

  Future<void> _insertSignature() async {
    final pg = _activePage;
    if (pg == null) return;
    final png = await PdfEditorDialogs.showQuickSignaturePad(context);
    if (png == null) return;
    _pushUndoSnapshot();
    final el = PdfImageElement(
      id: 'sig_${DateTime.now().microsecondsSinceEpoch}',
      x: 0.52,
      y: 0.72,
      w: 0.34,
      h: 0.14,
      bytes: png,
      isSignature: true,
    );
    setState(() {
      pg.elements.add(el);
      _selectedElementId = el.id;
      _tool = _EditorTool.select;
    });
  }

  Future<void> _insertStamp() async {
    final pg = _activePage;
    if (pg == null) return;
    final stamp = await PdfEditorDialogs.showStampPicker(context);
    if (stamp == null) return;
    _pushUndoSnapshot();
    setState(() {
      pg.elements.add(stamp);
      _selectedElementId = stamp.id;
      _tool = _EditorTool.select;
    });
  }

  Future<void> _insertNote() async {
    final pg = _activePage;
    if (pg == null) return;
    final note = await PdfEditorDialogs.showNoteEditor(context);
    if (note == null) return;
    _pushUndoSnapshot();
    setState(() {
      pg.elements.add(note);
      _selectedElementId = note.id;
      _tool = _EditorTool.select;
    });
  }

  Future<void> _openEditTextSheet() async {
    await PdfEditorDialogs.showEditTextSheet(
      context,
      sourceBytes: _sourcePdfBytes,
      onReplaced: (updatedBytes, count) {
        setState(() {
          _sourcePdfBytes = updatedBytes;
          _rasterCache.clear();
          _rasterizing.clear();
        });
        _ensurePageRasterized(_currentPageIdx);
        Get.snackbar('Text Updated', 'Replaced $count match(es) directly inside PDF.');
      },
      onAddReplacementOverlay: () => _addTextBox(whiteOutPreset: true),
    );
  }

  Future<void> _openPageManager() async {
    await PdfEditorDialogs.showPageManagerSheet(
      context,
      pages: _pages,
      currentIndex: _currentPageIdx,
      watermark: _watermarkText,
      addPageNumbers: _addPageNumbers,
      onSelectPage: (idx) {
        setState(() {
          _currentPageIdx = idx;
          _selectedElementId = null;
        });
        _ensurePageRasterized(idx);
      },
      onAddPage: _addNewPage,
      onDuplicatePage: (idx) {
        _pushUndoSnapshot();
        setState(() {
          _pages.insert(idx + 1, _pages[idx].clone());
        });
      },
      onRotatePage: (idx) {
        _pushUndoSnapshot();
        setState(() {
          _pages[idx].rotationQuarterTurns =
              (_pages[idx].rotationQuarterTurns + 1) % 4;
        });
      },
      onDeletePage: (idx) {
        if (_pages.length <= 1) return;
        _pushUndoSnapshot();
        setState(() {
          _pages.removeAt(idx);
          _currentPageIdx = _currentPageIdx.clamp(0, _pages.length - 1);
          _selectedElementId = null;
        });
      },
      onMovePage: (from, to) {
        if (to < 0 || to >= _pages.length) return;
        _pushUndoSnapshot();
        setState(() {
          final pg = _pages.removeAt(from);
          _pages.insert(to, pg);
          if (_currentPageIdx == from) _currentPageIdx = to;
        });
      },
      onUpdateGlobals: (wm, nums) {
        setState(() {
          _watermarkText = wm;
          _addPageNumbers = nums;
        });
      },
    );
  }

  void _deleteSelected() {
    final pg = _activePage;
    if (pg == null || _selectedElementId == null) return;
    _pushUndoSnapshot();
    setState(() {
      pg.elements.removeWhere((e) => e.id == _selectedElementId);
      _selectedElementId = null;
    });
  }

  Future<void> _saveEditedPdf() async {
    if (_pages.isEmpty) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Edited PDF',
    );
    if (!allowed || !mounted) return;

    setState(() => _busy = true);
    try {
      // Ensure every original page that has overlays/redactions/rotations is rasterized.
      final src = _sourcePdfBytes;
      final neededSrcIndices = _pages
          .where((p) => !p.isNewPage && (p.hasEdits || _pages.any((x) => x.elements.isNotEmpty || x.rotationQuarterTurns != 0)))
          .map((p) => p.sourceIndex)
          .toSet();
      if (src != null) {
        for (final srcIdx in neededSrcIndices) {
          if (!_rasterCache.containsKey(srcIdx)) {
            final stream = Printing.raster(src, pages: [srcIdx], dpi: 150);
            await for (final pg in stream) {
              _rasterCache[srcIdx] = await pg.toPng();
              break;
            }
          }
        }
      }

      // Preload TTF bytes for any custom or bundled fonts used in text overlays.
      final fontCache = <String, Uint8List>{};
      for (final p in _pages) {
        for (final e in p.elements) {
          if (e is PdfTextElement && !fontCache.containsKey(e.fontFamily)) {
            final b = await OfficeFonts.loadFontBytes(e.fontFamily);
            if (b != null) fontCache[e.fontFamily] = b;
          }
        }
      }

      final result = await PdfEditorEngine.exportEditedPdf(
        sourcePdfBytes: src,
        pages: _pages,
        rasterizedSourcePages: _rasterCache,
        fontBytesCache: fontCache,
        watermarkText: _watermarkText,
        addPageNumbers: _addPageNumbers,
        title: _fileName,
      );

      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: result,
        filename: 'Edited_${_fileName.endsWith('.pdf') ? _fileName : '$_fileName.pdf'}',
        folder: 'PDF Exports',
        tags: const ['edited', 'pdf'],
      );
      Get.snackbar(
        'PDF Saved',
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
    final pg = _activePage;
    final scheme = Theme.of(context).colorScheme;
    final selectedEl = (pg != null && _selectedElementId != null)
        ? pg.elements.where((e) => e.id == _selectedElementId).firstOrNull
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _pages.isEmpty ? 'PDF Editor Studio' : _fileName,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          LabeledToolButton(
            icon: Icons.folder_open_rounded,
            label: 'Open',
            onPressed: _pickPdf,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          if (_pages.isNotEmpty) ...[
            LabeledToolButton(
              icon: Icons.undo_rounded,
              label: 'Undo',
              onPressed: _undoStack.isEmpty ? null : _undo,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
            LabeledToolButton(
              icon: Icons.redo_rounded,
              label: 'Redo',
              onPressed: _redoStack.isEmpty ? null : _redo,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
            LabeledToolButton(
              icon: Icons.save_rounded,
              label: 'Save PDF',
              iconColor: scheme.primary,
              onPressed: _busy ? null : _saveEditedPdf,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_pages.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(
                          Icons.edit_document,
                          color: Color(0xFFDC2626),
                          size: 36,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'PDF Editor Studio',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Add pages, edit text, insert images & signatures, draw, highlight, stamp, redact, and reorder pages offline.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: _pickPdf,
                            icon: const Icon(Icons.upload_file_rounded),
                            label: const Text('Open PDF'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _createNewBlankPdf,
                            icon: const Icon(Icons.note_add_rounded),
                            label: const Text('New Blank PDF'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            // Contextual sub-bar for active tool (Draw colors, Shape picker, Selected item actions)
            if (selectedEl != null && _tool == _EditorTool.select)
              Container(
                color: scheme.primaryContainer.withValues(alpha: 0.55),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    Text(
                      switch (selectedEl) {
                        PdfTextElement() => 'Text Box',
                        PdfImageElement() =>
                          selectedEl.isSignature ? 'Signature' : 'Image',
                        PdfDrawElement() => 'Drawing',
                        PdfShapeElement() => selectedEl.kind.label,
                        PdfStampElement() => 'Stamp',
                        PdfNoteElement() => 'Comment Note',
                      },
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                    const Spacer(),
                    if (selectedEl is PdfTextElement || selectedEl is PdfNoteElement)
                      TextButton.icon(
                        onPressed: _editSelectedElement,
                        icon: const Icon(Icons.edit_rounded, size: 16),
                        label: const Text('Edit'),
                      ),
                    TextButton.icon(
                      onPressed: _deleteSelected,
                      icon: Icon(Icons.delete_outline_rounded, size: 16, color: scheme.error),
                      label: Text('Delete', style: TextStyle(color: scheme.error)),
                    ),
                  ],
                ),
              )
            else if (_tool == _EditorTool.draw ||
                _tool == _EditorTool.highlight ||
                _tool == _EditorTool.shape)
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    if (_tool == _EditorTool.shape) ...[
                      for (final kind in PdfShapeKind.values.where((k) => k != PdfShapeKind.redact))
                        Padding(
                          padding: const EdgeInsets.only(right: 6, top: 6, bottom: 6),
                          child: ChoiceChip(
                            label: Text(kind.label, style: const TextStyle(fontSize: 11)),
                            selected: _activeShapeKind == kind,
                            onSelected: (_) => setState(() => _activeShapeKind = kind),
                          ),
                        ),
                      const VerticalDivider(width: 14),
                    ],
                    for (final c in (_tool == _EditorTool.highlight
                        ? const [0xFFFEF08A, 0xFFBBF7D0, 0xFFBAE6FD, 0xFFFBCFE8, 0xFFFED7AA]
                        : const [0xFF0F172A, 0xFF1D4ED8, 0xFFDC2626, 0xFF15803D, 0xFF7C3AED, 0xFFEA580C]))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                        child: InkWell(
                          onTap: () => setState(() => _activeColorHex = c),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _activeColorHex == c
                                    ? scheme.primary
                                    : Colors.black26,
                                width: _activeColorHex == c ? 3 : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_tool != _EditorTool.shape) ...[
                      const SizedBox(width: 8),
                      Center(
                        child: Text(
                          '${_strokeWidth.round()}px',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                      SizedBox(
                        width: 96,
                        child: Slider(
                          value: _strokeWidth,
                          min: _tool == _EditorTool.highlight ? 8 : 1.5,
                          max: _tool == _EditorTool.highlight ? 26 : 12,
                          onChanged: (v) => setState(() => _strokeWidth = v),
                        ),
                      ),
                    ],
                  ],
                ),
              )
            else if (_tool == _EditorTool.redact)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                color: Colors.black87,
                child: const Text(
                  'Drag across sensitive text/images to draw a permanent black redaction (burned out on export).',
                  style: TextStyle(color: Colors.white, fontSize: 11.5),
                ),
              ),

            // Interactive Page Canvas
            Expanded(
              child: Container(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
                child: Center(
                  child: InteractiveViewer(
                    panEnabled: _tool == _EditorTool.select && _selectedElementId == null,
                    scaleEnabled: _tool == _EditorTool.select,
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: _buildPageCanvas(pg!),
                    ),
                  ),
                ),
              ),
            ),

            // Page navigation bar
            Container(
              height: 44,
              decoration: BoxDecoration(
                color: Theme.of(context).cardTheme.color,
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: _currentPageIdx > 0
                        ? () {
                            setState(() {
                              _currentPageIdx--;
                              _selectedElementId = null;
                            });
                            _ensurePageRasterized(_currentPageIdx);
                          }
                        : null,
                  ),
                  Text(
                    'Page ${_currentPageIdx + 1} / ${_pages.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: _currentPageIdx < _pages.length - 1
                        ? () {
                            setState(() {
                              _currentPageIdx++;
                              _selectedElementId = null;
                            });
                            _ensurePageRasterized(_currentPageIdx);
                          }
                        : null,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _addNewPage,
                    icon: const Icon(Icons.note_add_rounded, size: 17),
                    label: const Text('Add Page', style: TextStyle(fontSize: 12)),
                  ),
                  IconButton(
                    tooltip: 'Rotate Page 90°',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.rotate_right_rounded, size: 20),
                    onPressed: () {
                      _pushUndoSnapshot();
                      setState(() {
                        pg.rotationQuarterTurns = (pg.rotationQuarterTurns + 1) % 4;
                      });
                    },
                  ),
                ],
              ),
            ),

            // Bottom Labeled Tool Strip (all 12 tools clearly named!)
            Container(
              height: 58,
              decoration: BoxDecoration(
                color: Theme.of(context).cardTheme.color,
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              child: SafeArea(
                top: false,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  children: [
                    LabeledToolButton(
                      icon: Icons.touch_app_rounded,
                      label: 'Select',
                      isSelected: _tool == _EditorTool.select,
                      onPressed: () => setState(() => _tool = _EditorTool.select),
                    ),
                    LabeledToolButton(
                      icon: Icons.text_fields_rounded,
                      label: 'Add Text',
                      onPressed: () => _addTextBox(),
                    ),
                    LabeledToolButton(
                      icon: Icons.find_replace_rounded,
                      label: 'Edit Text',
                      onPressed: _openEditTextSheet,
                    ),
                    LabeledToolButton(
                      icon: Icons.add_photo_alternate_rounded,
                      label: 'Image',
                      onPressed: _insertImageFlow,
                    ),
                    LabeledToolButton(
                      icon: Icons.draw_rounded,
                      label: 'Sign',
                      onPressed: _insertSignature,
                    ),
                    LabeledToolButton(
                      icon: Icons.brush_rounded,
                      label: 'Draw',
                      isSelected: _tool == _EditorTool.draw,
                      onPressed: () => setState(() {
                        _tool = _EditorTool.draw;
                        _selectedElementId = null;
                        if (_activeColorHex == 0xFFFEF08A) _activeColorHex = 0xFF1D4ED8;
                      }),
                    ),
                    LabeledToolButton(
                      icon: Icons.highlight_rounded,
                      label: 'Highlight',
                      isSelected: _tool == _EditorTool.highlight,
                      onPressed: () => setState(() {
                        _tool = _EditorTool.highlight;
                        _selectedElementId = null;
                        _activeColorHex = 0xFFFEF08A;
                        _strokeWidth = 14;
                      }),
                    ),
                    LabeledToolButton(
                      icon: Icons.category_rounded,
                      label: 'Shape',
                      isSelected: _tool == _EditorTool.shape,
                      onPressed: () => setState(() {
                        _tool = _EditorTool.shape;
                        _selectedElementId = null;
                      }),
                    ),
                    LabeledToolButton(
                      icon: Icons.approval_rounded,
                      label: 'Stamp',
                      onPressed: _insertStamp,
                    ),
                    LabeledToolButton(
                      icon: Icons.visibility_off_rounded,
                      label: 'Redact',
                      isSelected: _tool == _EditorTool.redact,
                      onPressed: () => setState(() {
                        _tool = _EditorTool.redact;
                        _selectedElementId = null;
                      }),
                    ),
                    LabeledToolButton(
                      icon: Icons.sticky_note_2_rounded,
                      label: 'Note',
                      onPressed: _insertNote,
                    ),
                    LabeledToolButton(
                      icon: Icons.auto_awesome_motion_rounded,
                      label: 'Pages',
                      onPressed: _openPageManager,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPageCanvas(PdfEditorPage pg) {
    final rot = ((pg.rotationQuarterTurns % 4) + 4) % 4;
    final isSwapped = rot == 1 || rot == 3;
    final aspect = isSwapped ? (pg.heightPt / pg.widthPt) : (pg.widthPt / pg.heightPt);
    final pngBg = !pg.isNewPage ? _rasterCache[pg.sourceIndex] : null;

    return AspectRatio(
      aspectRatio: aspect,
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final cw = constraints.maxWidth;
          final ch = constraints.maxHeight;

          return Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _tool == _EditorTool.select
                    ? () => setState(() => _selectedElementId = null)
                    : null,
                onPanStart: _tool == _EditorTool.select
                    ? null
                    : (d) {
                        final nx = (d.localPosition.dx / cw).clamp(0.0, 1.0);
                        final ny = (d.localPosition.dy / ch).clamp(0.0, 1.0);
                        if (_tool == _EditorTool.draw || _tool == _EditorTool.highlight) {
                          setState(() {
                            _activeStroke = [PdfDrawPoint(nx, ny)];
                          });
                        } else if (_tool == _EditorTool.shape || _tool == _EditorTool.redact) {
                          setState(() {
                            _shapeDragStart = Offset(nx, ny);
                            _shapeDragCurrent = Offset(nx, ny);
                          });
                        }
                      },
                onPanUpdate: _tool == _EditorTool.select
                    ? null
                    : (d) {
                        final nx = (d.localPosition.dx / cw).clamp(0.0, 1.0);
                        final ny = (d.localPosition.dy / ch).clamp(0.0, 1.0);
                        if ((_tool == _EditorTool.draw || _tool == _EditorTool.highlight) &&
                            _activeStroke != null) {
                          setState(() => _activeStroke!.add(PdfDrawPoint(nx, ny)));
                        } else if ((_tool == _EditorTool.shape || _tool == _EditorTool.redact) &&
                            _shapeDragStart != null) {
                          setState(() => _shapeDragCurrent = Offset(nx, ny));
                        }
                      },
                onPanEnd: _tool == _EditorTool.select
                    ? null
                    : (_) {
                        if ((_tool == _EditorTool.draw || _tool == _EditorTool.highlight) &&
                            _activeStroke != null &&
                            _activeStroke!.length >= 2) {
                          _pushUndoSnapshot();
                          final isHl = _tool == _EditorTool.highlight;
                          setState(() {
                            pg.elements.add(
                              PdfDrawElement(
                                id: 'd_${DateTime.now().microsecondsSinceEpoch}',
                                points: List<PdfDrawPoint>.from(_activeStroke!),
                                colorHex: _activeColorHex,
                                strokeWidth: _strokeWidth,
                                opacity: isHl ? 0.42 : 1.0,
                                isHighlighter: isHl,
                              ),
                            );
                            _activeStroke = null;
                          });
                        } else if ((_tool == _EditorTool.shape || _tool == _EditorTool.redact) &&
                            _shapeDragStart != null &&
                            _shapeDragCurrent != null) {
                          final x = math.min(_shapeDragStart!.dx, _shapeDragCurrent!.dx);
                          final y = math.min(_shapeDragStart!.dy, _shapeDragCurrent!.dy);
                          final w = (_shapeDragCurrent!.dx - _shapeDragStart!.dx).abs();
                          final h = (_shapeDragCurrent!.dy - _shapeDragStart!.dy).abs();
                          if (w > 0.02 || h > 0.02) {
                            _pushUndoSnapshot();
                            final el = PdfShapeElement(
                              id: 'sh_${DateTime.now().microsecondsSinceEpoch}',
                              x: x,
                              y: y,
                              w: w.clamp(0.03, 1.0),
                              h: h.clamp(0.02, 1.0),
                              kind: _tool == _EditorTool.redact
                                  ? PdfShapeKind.redact
                                  : _activeShapeKind,
                              colorHex: _tool == _EditorTool.redact
                                  ? 0xFF000000
                                  : _activeColorHex,
                              strokeWidth: 2.5,
                            );
                            setState(() {
                              pg.elements.add(el);
                              _selectedElementId = el.id;
                              _shapeDragStart = null;
                              _shapeDragCurrent = null;
                            });
                          } else {
                            setState(() {
                              _shapeDragStart = null;
                              _shapeDragCurrent = null;
                            });
                          }
                        }
                      },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Background: rasterized PDF page or blank/lined/grid/dotted template
                    if (pngBg != null)
                      RotatedBox(
                        quarterTurns: rot,
                        child: Image.memory(pngBg, fit: BoxFit.fill),
                      )
                    else if (!pg.isNewPage)
                      Center(
                        child: Text(
                          'Page ${pg.sourceIndex + 1}',
                          style: TextStyle(color: Colors.grey.shade400),
                        ),
                      )
                    else
                      CustomPaint(painter: _TemplatePainter(pg.template)),

                    // Permanent draw strokes & shapes layer
                    CustomPaint(
                      painter: _VectorLayerPainter(
                        elements: pg.elements,
                        activeStroke: _activeStroke,
                        activeStrokeColor: Color(_activeColorHex),
                        activeStrokeWidth: _strokeWidth,
                        activeStrokeIsHighlighter: _tool == _EditorTool.highlight,
                        dragStart: _shapeDragStart,
                        dragCurrent: _shapeDragCurrent,
                        dragKind: _tool == _EditorTool.redact
                            ? PdfShapeKind.redact
                            : _activeShapeKind,
                      ),
                    ),

                    // Interactive draggable/resizable overlay elements
                    for (final el in pg.elements)
                      if (el is! PdfDrawElement)
                        _buildOverlayWidget(el, cw, ch),

                    // Watermark live preview
                    if (_watermarkText.trim().isNotEmpty)
                      IgnorePointer(
                        child: Center(
                          child: Transform.rotate(
                            angle: -0.6,
                            child: Opacity(
                              opacity: 0.16,
                              child: Text(
                                _watermarkText.trim().toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Page number live preview
                    if (_addPageNumbers)
                      Positioned(
                        right: 10,
                        bottom: 6,
                        child: IgnorePointer(
                          child: Text(
                            'Page ${_currentPageIdx + 1} / ${_pages.length}',
                            style: const TextStyle(
                              fontSize: 9,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOverlayWidget(PdfOverlayElement el, double cw, double ch) {
    final isSelected = el.id == _selectedElementId && _tool == _EditorTool.select;
    final left = el.x * cw;
    final top = el.y * ch;
    final width = (el.w * cw).clamp(26.0, cw);
    final height = (el.h * ch).clamp(20.0, ch);

    Widget child;
    switch (el) {
      case PdfTextElement():
        child = Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          color: el.bgColorHex != null ? Color(el.bgColorHex!) : null,
          child: Text(
            el.text,
            style: TextStyle(
              fontFamily: OfficeFonts.byLabel(el.fontFamily).flutterFamily,
              fontSize: (el.fontSize * (cw / 595.28)).clamp(7.0, 56.0),
              color: Color(el.colorHex),
              fontWeight: el.bold ? FontWeight.w700 : FontWeight.w400,
              fontStyle: el.italic ? FontStyle.italic : FontStyle.normal,
              height: 1.15,
            ),
          ),
        );
      case PdfImageElement():
        child = Image.memory(el.bytes, fit: BoxFit.contain);
      case PdfStampElement():
        child = Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: Color(el.colorHex), width: 2),
            borderRadius: BorderRadius.circular(4),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              el.text.toUpperCase(),
              style: TextStyle(
                color: Color(el.colorHex),
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
          ),
        );
      case PdfNoteElement():
        child = Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Color(el.colorHex),
            border: Border.all(color: Colors.amber.shade800, width: 1),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            el.text,
            overflow: TextOverflow.fade,
            style: const TextStyle(fontSize: 9.5, color: Colors.black87),
          ),
        );
      case PdfShapeElement():
        child = const SizedBox.expand(); // Painted in _VectorLayerPainter
      case PdfDrawElement():
        child = const SizedBox.shrink();
    }

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: el is PdfTextElement ? null : height,
      child: GestureDetector(
        onTap: _tool == _EditorTool.select
            ? () => setState(() => _selectedElementId = el.id)
            : null,
        onDoubleTap: _tool == _EditorTool.select
            ? () {
                setState(() => _selectedElementId = el.id);
                _editSelectedElement();
              }
            : null,
        onPanStart: isSelected ? (_) => _pushUndoSnapshot() : null,
        onPanUpdate: isSelected
            ? (d) {
                setState(() {
                  el.x = (el.x + d.delta.dx / cw).clamp(0.0, 0.95);
                  el.y = (el.y + d.delta.dy / ch).clamp(0.0, 0.95);
                });
              }
            : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              decoration: isSelected
                  ? BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 1.5,
                      ),
                    )
                  : null,
              child: child,
            ),
            if (isSelected)
              Positioned(
                right: -8,
                bottom: -8,
                child: GestureDetector(
                  onPanStart: (_) => _pushUndoSnapshot(),
                  onPanUpdate: (d) {
                    setState(() {
                      el.w = (el.w + d.delta.dx / cw).clamp(0.06, 1.0 - el.x);
                      el.h = (el.h + d.delta.dy / ch).clamp(0.03, 1.0 - el.y);
                    });
                  },
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TemplatePainter extends CustomPainter {
  final PdfNewPageTemplate template;
  _TemplatePainter(this.template);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    if (template == PdfNewPageTemplate.blank) return;

    final p = Paint()
      ..color = Colors.blueGrey.shade100
      ..strokeWidth = 0.8;

    switch (template) {
      case PdfNewPageTemplate.lined:
        for (var y = 32.0; y < size.height - 20; y += 22) {
          canvas.drawLine(Offset(20, y), Offset(size.width - 20, y), p);
        }
        canvas.drawLine(
          const Offset(44, 0),
          Offset(44, size.height),
          Paint()
            ..color = Colors.red.shade100
            ..strokeWidth = 1,
        );
      case PdfNewPageTemplate.grid:
        for (var x = 20.0; x < size.width - 10; x += 20) {
          canvas.drawLine(Offset(x, 12), Offset(x, size.height - 12), p);
        }
        for (var y = 12.0; y < size.height - 10; y += 20) {
          canvas.drawLine(Offset(12, y), Offset(size.width - 12, y), p);
        }
      case PdfNewPageTemplate.dotted:
        final dot = Paint()..color = Colors.blueGrey.shade200;
        for (var x = 20.0; x < size.width - 12; x += 20) {
          for (var y = 20.0; y < size.height - 12; y += 20) {
            canvas.drawCircle(Offset(x, y), 1.2, dot);
          }
        }
      case PdfNewPageTemplate.blank:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _TemplatePainter oldDelegate) =>
      oldDelegate.template != template;
}

class _VectorLayerPainter extends CustomPainter {
  final List<PdfOverlayElement> elements;
  final List<PdfDrawPoint>? activeStroke;
  final Color activeStrokeColor;
  final double activeStrokeWidth;
  final bool activeStrokeIsHighlighter;
  final Offset? dragStart;
  final Offset? dragCurrent;
  final PdfShapeKind dragKind;

  _VectorLayerPainter({
    required this.elements,
    required this.activeStroke,
    required this.activeStrokeColor,
    required this.activeStrokeWidth,
    required this.activeStrokeIsHighlighter,
    required this.dragStart,
    required this.dragCurrent,
    required this.dragKind,
  });

  @override
  void paint(Canvas canvas, Size size) {
    void paintStroke(List<PdfDrawPoint> pts, Color color, double width, double opacity) {
      if (pts.length < 2) return;
      final paint = Paint()
        ..color = color.withValues(alpha: opacity)
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(pts.first.nx * size.width, pts.first.ny * size.height);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].nx * size.width, pts[i].ny * size.height);
      }
      canvas.drawPath(path, paint);
    }

    void paintShape(Rect rect, PdfShapeKind kind, Color color, double strokeW) {
      switch (kind) {
        case PdfShapeKind.redact:
          canvas.drawRect(rect, Paint()..color = Colors.black);
        case PdfShapeKind.filledRect:
          canvas.drawRect(
            rect,
            Paint()..color = color.withValues(alpha: 0.38),
          );
        case PdfShapeKind.rect:
          canvas.drawRect(
            rect,
            Paint()
              ..color = color
              ..strokeWidth = strokeW
              ..style = PaintingStyle.stroke,
          );
        case PdfShapeKind.circle:
          canvas.drawOval(
            rect,
            Paint()
              ..color = color
              ..strokeWidth = strokeW
              ..style = PaintingStyle.stroke,
          );
        case PdfShapeKind.line:
          canvas.drawLine(
            rect.topLeft,
            rect.bottomRight,
            Paint()
              ..color = color
              ..strokeWidth = strokeW
              ..strokeCap = StrokeCap.round,
          );
        case PdfShapeKind.arrow:
          final p = Paint()
            ..color = color
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(rect.topLeft, rect.bottomRight, p);
          final angle = math.atan2(
            rect.bottomRight.dy - rect.topLeft.dy,
            rect.bottomRight.dx - rect.topLeft.dx,
          );
          const head = 12.0;
          canvas.drawLine(
            rect.bottomRight,
            Offset(
              rect.bottomRight.dx - head * math.cos(angle - math.pi / 6),
              rect.bottomRight.dy - head * math.sin(angle - math.pi / 6),
            ),
            p,
          );
          canvas.drawLine(
            rect.bottomRight,
            Offset(
              rect.bottomRight.dx - head * math.cos(angle + math.pi / 6),
              rect.bottomRight.dy - head * math.sin(angle + math.pi / 6),
            ),
            p,
          );
      }
    }

    for (final el in elements) {
      if (el is PdfDrawElement) {
        paintStroke(el.points, Color(el.colorHex), el.strokeWidth, el.opacity);
      } else if (el is PdfShapeElement) {
        paintShape(
          Rect.fromLTWH(
            el.x * size.width,
            el.y * size.height,
            el.w * size.width,
            el.h * size.height,
          ),
          el.kind,
          Color(el.colorHex),
          el.strokeWidth,
        );
      }
    }

    if (activeStroke != null) {
      paintStroke(
        activeStroke!,
        activeStrokeColor,
        activeStrokeWidth,
        activeStrokeIsHighlighter ? 0.42 : 1.0,
      );
    }
    if (dragStart != null && dragCurrent != null) {
      final rect = Rect.fromPoints(
        Offset(dragStart!.dx * size.width, dragStart!.dy * size.height),
        Offset(dragCurrent!.dx * size.width, dragCurrent!.dy * size.height),
      );
      paintShape(
        rect,
        dragKind,
        dragKind == PdfShapeKind.redact ? Colors.black : activeStrokeColor,
        2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VectorLayerPainter oldDelegate) => true;
}
