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
import '../../../core/widgets/font_picker_sheet.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import 'pdf_editor_dialogs.dart';
import '../../../core/widgets/marquee_text.dart';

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
  final Uint8List? initialBytes;
  final String? initialFileName;

  const PdfAnnotatorView({
    super.key,
    this.initialBytes,
    this.initialFileName,
  });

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
  Map<int, List<PdfWordRun>> _pageWords = {};

  List<PdfEditorPage> _pages = [];
  int _currentPageIdx = 0;

  // Tool state
  _EditorTool _tool = _EditorTool.select;
  String? _selectedElementId;
  int _activeColorHex = 0xFF1D4ED8;
  double _strokeWidth = 3.0;
  double _highlightOpacity = 0.42;
  String _defaultFontFamily = 'Inter';
  PdfShapeKind _activeShapeKind = PdfShapeKind.rect;

  // Live drawing state
  List<PdfDrawPoint>? _activeStroke;
  Offset? _shapeDragStart;
  Offset? _shapeDragCurrent;

  // Inline on-document Word-style text editor state
  String? _editingElementId;
  final TextEditingController _inlineTextCtrl = TextEditingController();
  final FocusNode _inlineFocusNode = FocusNode();
  String _inlineOriginalText = '';
  bool _inlineIsNew = false;
  DateTime? _lastEmptyTapAt;
  Offset? _lastEmptyTapPos;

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
  void dispose() {
    _inlineTextCtrl.dispose();
    _inlineFocusNode.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialBytes != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openBytes(
            widget.initialFileName ?? 'Document.pdf',
            widget.initialBytes!,
          );
        }
      });
      return;
    }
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

  Map<int, List<PdfWordRun>> _safeExtractWords(Uint8List bytes) {
    try {
      return PdfEditorEngine.extractPositionedWords(bytes);
    } catch (_) {
      return {};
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
    final extracted = _safeExtractWords(bytes);
    setState(() {
      _fileName = name;
      _sourcePdfBytes = bytes;
      _rasterCache.clear();
      _rasterizing.clear();
      _pageWords = extracted;
      _pages = List.generate(
        info.pageCount,
        (i) => PdfEditorPage(sourceIndex: i),
      );
      _currentPageIdx = 0;
      _selectedElementId = null;
      _editingElementId = null;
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
      _pageWords = {};
      _pages = [PdfEditorPage(sourceIndex: -1, template: PdfNewPageTemplate.blank)];
      _currentPageIdx = 0;
      _selectedElementId = null;
      _editingElementId = null;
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
    _inlineFocusNode.unfocus();
    _redoStack.add(_pages.map((p) => p.clone()).toList());
    setState(() {
      _pages = _undoStack.removeLast();
      _currentPageIdx = _currentPageIdx.clamp(0, math.max(0, _pages.length - 1));
      _selectedElementId = null;
      _editingElementId = null;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _inlineFocusNode.unfocus();
    _undoStack.add(_pages.map((p) => p.clone()).toList());
    setState(() {
      _pages = _redoStack.removeLast();
      _currentPageIdx = _currentPageIdx.clamp(0, math.max(0, _pages.length - 1));
      _selectedElementId = null;
      _editingElementId = null;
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
    final initial = PdfTextElement(
      id: 't_${DateTime.now().microsecondsSinceEpoch}',
      x: 0.12,
      y: whiteOutPreset ? 0.22 : 0.16,
      w: 0.56,
      h: 0.08,
      text: '',
      fontFamily: _defaultFontFamily,
      bgColorHex: whiteOutPreset ? 0xFFFFFFFF : null,
    );
    final el = await PdfEditorDialogs.showTextEditor(context, existing: initial);
    final pg = _activePage;
    if (el == null || pg == null) return;
    _pushUndoSnapshot();
    setState(() {
      _defaultFontFamily = el.fontFamily;
      pg.elements.add(el);
      _selectedElementId = el.id;
      _tool = _EditorTool.select;
    });
  }

  Future<void> _pickQuickFont() async {
    final pg = _activePage;
    final selectedEl = (pg != null && _selectedElementId != null)
        ? pg.elements.where((e) => e.id == _selectedElementId).firstOrNull
        : null;
    final currentFont =
        selectedEl is PdfTextElement ? selectedEl.fontFamily : _defaultFontFamily;
    final picked = await FontPickerSheet.show(
      context,
      selectedFont: currentFont,
      title: selectedEl is PdfTextElement
          ? 'Change Selected Text Font'
          : 'Default Font for New Text',
    );
    if (picked == null || !mounted) return;
    if (selectedEl is PdfTextElement) {
      _pushUndoSnapshot();
      setState(() {
        selectedEl.fontFamily = picked;
        _defaultFontFamily = picked;
      });
    } else {
      setState(() => _defaultFontFamily = picked);
      Get.snackbar(
        'Font Selected',
        'Using $picked — tap Add Text to write on this page.',
      );
    }
  }

  String _fontFamilyForHint(String hint) => switch (hint) {
        'serif' => 'PT Serif',
        'mono' => 'JetBrains Mono',
        _ => 'Inter',
      };

  PdfWordRun? _hitTestPdfWord(
    Offset normPos,
    PdfEditorPage pg,
    double cw,
    double ch,
  ) {
    if (pg.isNewPage) return null;
    final words = _pageWords[pg.sourceIndex];
    if (words == null || words.isEmpty) return null;

    final padX = 4.0 / math.max(cw, 1.0);
    final padY = 5.0 / math.max(ch, 1.0);
    PdfWordRun? best;
    var bestDist = double.infinity;

    for (final w in words) {
      if (normPos.dx >= w.x - padX &&
          normPos.dx <= w.x + w.w + padX &&
          normPos.dy >= w.y - padY &&
          normPos.dy <= w.y + w.h + padY) {
        final cx = w.x + w.w * 0.5;
        final cy = w.y + w.h * 0.5;
        final dx = normPos.dx - cx;
        final dy = normPos.dy - cy;
        final dist = dx * dx + dy * dy;
        if (dist < bestDist) {
          bestDist = dist;
          best = w;
        }
      }
    }
    return best;
  }

  int _charOffsetForTap(String text, double leftNorm, double widthNorm, double tapNormX) {
    if (text.isEmpty) return 0;
    final rel = ((tapNormX - leftNorm) / math.max(widthNorm, 0.001)).clamp(0.0, 1.0);
    return (rel * text.length).round().clamp(0, text.length);
  }

  void _editPdfWord(PdfWordRun word, double tapNormX) {
    final pg = _activePage;
    if (pg == null) return;
    _commitInlineEdit();

    // If the user already edited this exact PDF word earlier, reopen it directly.
    final existing = pg.elements.whereType<PdfTextElement>().where((el) {
      return el.isWordReplacement &&
          el.originalWord == word.text &&
          (el.x - word.x).abs() < 0.025 &&
          (el.y - word.y).abs() < 0.025;
    }).firstOrNull;
    if (existing != null) {
      final offset = _charOffsetForTap(existing.text, existing.x, existing.w, tapNormX);
      _startInlineEdit(existing, initialCursorOffset: offset);
      return;
    }

    _pushUndoSnapshot();
    final x = (word.x - 0.002).clamp(0.0, 0.96);
    final y = (word.y - 0.001).clamp(0.0, 0.96);
    final coverW = (word.w + 0.008).clamp(0.015, 1.0 - x);
    final coverH = (word.h + 0.004).clamp(0.014, 0.25);
    final cursorOffset = _charOffsetForTap(word.text, word.x, word.w, tapNormX);

    final el = PdfTextElement(
      id: 'w_${DateTime.now().microsecondsSinceEpoch}',
      x: x,
      y: y,
      w: (coverW + 0.018).clamp(0.04, 1.0 - x),
      h: coverH,
      text: word.text,
      fontFamily: _fontFamilyForHint(word.fontHint),
      fontSize: (word.fontSizePt * (595.28 / math.max(pg.widthPt, 1.0)))
          .clamp(6.0, 72.0),
      colorHex: word.colorHex,
      bgColorHex: 0xFFFFFFFF,
      bold: word.bold,
      italic: word.italic,
      coverW: coverW,
      coverH: coverH,
      originalWord: word.text,
    );

    setState(() {
      _tool = _EditorTool.select;
      pg.elements.add(el);
      _selectedElementId = el.id;
    });
    _startInlineEdit(
      el,
      isNew: true,
      initialCursorOffset: cursorOffset,
    );
  }

  void _createInlineTextAt(Offset normPos, {required bool whiteOut}) {
    final pg = _activePage;
    if (pg == null) return;
    _commitInlineEdit();
    _pushUndoSnapshot();

    const defaultW = 0.44;
    const defaultH = 0.06;
    final x = normPos.dx.clamp(0.02, 1.0 - defaultW);
    final y = (normPos.dy - 0.025).clamp(0.02, 0.91);

    final el = PdfTextElement(
      id: 't_${DateTime.now().microsecondsSinceEpoch}',
      x: x,
      y: y,
      w: defaultW,
      h: defaultH,
      text: '',
      fontFamily: _defaultFontFamily,
      colorHex: whiteOut ? 0xFF0F172A : _activeColorHex,
      bgColorHex: whiteOut ? 0xFFFFFFFF : null,
      fontSize: 15,
    );

    setState(() {
      _tool = _EditorTool.select;
      pg.elements.add(el);
      _selectedElementId = el.id;
    });
    _startInlineEdit(el, isNew: true, initialCursorOffset: 0);
  }

  void _startInlineEdit(
    PdfTextElement el, {
    bool isNew = false,
    int? initialCursorOffset,
  }) {
    if (_editingElementId != null && _editingElementId != el.id) {
      _commitInlineEdit();
    }
    _inlineOriginalText = el.text;
    _inlineIsNew = isNew;
    final offset = (initialCursorOffset ?? el.text.length).clamp(0, el.text.length);
    _inlineTextCtrl.value = TextEditingValue(
      text: el.text,
      selection: TextSelection.collapsed(offset: offset),
    );
    setState(() {
      _tool = _EditorTool.select;
      _selectedElementId = el.id;
      _editingElementId = el.id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingElementId == el.id) {
        _inlineFocusNode.requestFocus();
      }
    });
  }

  void _commitInlineEdit() {
    final editId = _editingElementId;
    if (editId == null) return;
    final pg = _activePage;
    final newText = _inlineTextCtrl.text;
    _inlineFocusNode.unfocus();

    setState(() {
      _editingElementId = null;
      if (pg != null) {
        final idx = pg.elements.indexWhere((e) => e.id == editId);
        if (idx >= 0 && pg.elements[idx] is PdfTextElement) {
          final el = pg.elements[idx] as PdfTextElement;
          if (el.isWordReplacement) {
            if (_inlineIsNew && newText == el.originalWord) {
              // User tapped a word and exited without changing a single character.
              pg.elements.removeAt(idx);
              if (_selectedElementId == editId) _selectedElementId = null;
            } else {
              if (!_inlineIsNew && el.text != newText) {
                _pushUndoSnapshot();
              }
              // Keep even empty replacement so the white-out patch erases the deleted PDF word!
              el.text = newText;
              if (_selectedElementId == editId) _selectedElementId = null;
            }
          } else if (newText.trim().isEmpty) {
            pg.elements.removeAt(idx);
            if (_selectedElementId == editId) _selectedElementId = null;
          } else {
            if (!_inlineIsNew && el.text != newText) {
              _pushUndoSnapshot();
            }
            el.text = newText;
          }
        }
      }
      _inlineIsNew = false;
    });
  }

  void _cancelInlineEdit() {
    final editId = _editingElementId;
    if (editId == null) return;
    final pg = _activePage;
    _inlineFocusNode.unfocus();

    setState(() {
      _editingElementId = null;
      if (pg != null) {
        final idx = pg.elements.indexWhere((e) => e.id == editId);
        if (idx >= 0 && pg.elements[idx] is PdfTextElement) {
          if (_inlineIsNew) {
            pg.elements.removeAt(idx);
            if (_selectedElementId == editId) _selectedElementId = null;
          } else {
            (pg.elements[idx] as PdfTextElement).text = _inlineOriginalText;
          }
        }
      }
      _inlineIsNew = false;
    });
  }

  Future<void> _openTextStyleDialog(PdfTextElement el) async {
    _commitInlineEdit();
    final updated =
        await PdfEditorDialogs.showTextEditor(context, existing: el.clone());
    final pg = _activePage;
    if (updated == null || pg == null) return;
    _pushUndoSnapshot();
    setState(() {
      final idx = pg.elements.indexWhere((e) => e.id == el.id);
      if (idx >= 0) pg.elements[idx] = updated;
      _defaultFontFamily = updated.fontFamily;
    });
  }

  Future<void> _editSelectedElement() async {
    final pg = _activePage;
    if (pg == null || _selectedElementId == null) return;
    final el = pg.elements.where((e) => e.id == _selectedElementId).firstOrNull;
    if (el == null) return;

    if (el is PdfTextElement) {
      _startInlineEdit(el);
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
        final extracted = _safeExtractWords(updatedBytes);
        setState(() {
          _sourcePdfBytes = updatedBytes;
          _pageWords = extracted;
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

  void _duplicateSelected() {
    final pg = _activePage;
    if (pg == null || _selectedElementId == null) return;
    final el = pg.elements.where((e) => e.id == _selectedElementId).firstOrNull;
    if (el == null) return;
    _pushUndoSnapshot();
    final copy = el.clone();
    final newId = 'dup_${DateTime.now().microsecondsSinceEpoch}';
    final shiftedX = (copy.x + 0.04).clamp(0.0, 0.85);
    final shiftedY = (copy.y + 0.04).clamp(0.0, 0.85);
    final rebuilt = switch (copy) {
      PdfTextElement() => PdfTextElement(
          id: newId,
          x: shiftedX,
          y: shiftedY,
          w: copy.w,
          h: copy.h,
          text: copy.text,
          fontFamily: copy.fontFamily,
          fontSize: copy.fontSize,
          colorHex: copy.colorHex,
          bgColorHex: copy.bgColorHex,
          borderColorHex: copy.borderColorHex,
          bold: copy.bold,
          italic: copy.italic,
          underline: copy.underline,
          textAlign: copy.textAlign,
        ),
      PdfImageElement() => PdfImageElement(
          id: newId,
          x: shiftedX,
          y: shiftedY,
          w: copy.w,
          h: copy.h,
          bytes: copy.bytes,
          isSignature: copy.isSignature,
          opacity: copy.opacity,
        ),
      PdfDrawElement() => PdfDrawElement(
          id: newId,
          points: copy.points
              .map((p) => PdfDrawPoint((p.nx + 0.03).clamp(0, 1), (p.ny + 0.03).clamp(0, 1)))
              .toList(),
          colorHex: copy.colorHex,
          strokeWidth: copy.strokeWidth,
          opacity: copy.opacity,
          isHighlighter: copy.isHighlighter,
        ),
      PdfShapeElement() => PdfShapeElement(
          id: newId,
          x: shiftedX,
          y: shiftedY,
          w: copy.w,
          h: copy.h,
          kind: copy.kind,
          colorHex: copy.colorHex,
          strokeWidth: copy.strokeWidth,
          opacity: copy.opacity,
        ),
      PdfStampElement() => PdfStampElement(
          id: newId,
          x: shiftedX,
          y: shiftedY,
          w: copy.w,
          h: copy.h,
          text: copy.text,
          colorHex: copy.colorHex,
        ),
      PdfNoteElement() => PdfNoteElement(
          id: newId,
          x: shiftedX,
          y: shiftedY,
          w: copy.w,
          h: copy.h,
          text: copy.text,
          colorHex: copy.colorHex,
        ),
    };
    setState(() {
      pg.elements.add(rebuilt);
      _selectedElementId = newId;
    });
  }

  void _deleteSelected() {
    final pg = _activePage;
    if (pg == null || _selectedElementId == null) return;
    _inlineFocusNode.unfocus();
    _pushUndoSnapshot();
    setState(() {
      pg.elements.removeWhere((e) => e.id == _selectedElementId);
      _selectedElementId = null;
      _editingElementId = null;
    });
  }

  Future<void> _saveEditedPdf() async {
    _commitInlineEdit();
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
        title: MarqueeText(
          _pages.isEmpty ? 'PDF Editor Studio' : _fileName,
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
              child: SafeArea(
                top: false,
                child: Center(
                  child: SingleChildScrollView(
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
              ),
            )
          else ...[
            // Contextual sub-bar for active tool / selected element
            if (selectedEl != null && _tool == _EditorTool.select)
              Container(
                height: 46,
                color: scheme.primaryContainer.withValues(alpha: 0.65),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: ListView(
                  key: const ValueKey('ctx_selected'),
                  scrollDirection: Axis.horizontal,
                  children: [
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          switch (selectedEl) {
                            PdfTextElement() => 'Text',
                            PdfImageElement() =>
                              selectedEl.isSignature ? 'Signature' : 'Image',
                            PdfDrawElement() => 'Drawing',
                            PdfShapeElement() => selectedEl.kind.label,
                            PdfStampElement() => 'Stamp',
                            PdfNoteElement() => 'Note',
                          },
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    if (selectedEl is PdfTextElement) ...[
                      TextButton.icon(
                        onPressed: _pickQuickFont,
                        icon: const Icon(Icons.font_download_outlined, size: 16),
                        label: Text(
                          selectedEl.fontFamily,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Smaller',
                        onPressed: () {
                          _pushUndoSnapshot();
                          setState(() {
                            selectedEl.fontSize =
                                (selectedEl.fontSize - 2).clamp(8, 48);
                          });
                        },
                        icon: const Icon(Icons.remove_circle_outline, size: 18),
                      ),
                      Center(
                        child: Text(
                          '${selectedEl.fontSize.round()}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Larger',
                        onPressed: () {
                          _pushUndoSnapshot();
                          setState(() {
                            selectedEl.fontSize =
                                (selectedEl.fontSize + 2).clamp(8, 48);
                          });
                        },
                        icon: const Icon(Icons.add_circle_outline, size: 18),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Bold',
                        isSelected: selectedEl.bold,
                        onPressed: () {
                          _pushUndoSnapshot();
                          setState(() => selectedEl.bold = !selectedEl.bold);
                        },
                        icon: const Icon(Icons.format_bold_rounded, size: 18),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Italic',
                        isSelected: selectedEl.italic,
                        onPressed: () {
                          _pushUndoSnapshot();
                          setState(() => selectedEl.italic = !selectedEl.italic);
                        },
                        icon: const Icon(Icons.format_italic_rounded, size: 18),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Underline',
                        isSelected: selectedEl.underline,
                        onPressed: () {
                          _pushUndoSnapshot();
                          setState(
                            () => selectedEl.underline = !selectedEl.underline,
                          );
                        },
                        icon: const Icon(
                          Icons.format_underlined_rounded,
                          size: 18,
                        ),
                      ),
                    ],
                    if (selectedEl is PdfImageElement) ...[
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.only(left: 6),
                          child: Text(
                            'Opacity',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 100,
                        child: Slider(
                          value: selectedEl.opacity,
                          min: 0.2,
                          max: 1.0,
                          onChanged: (v) =>
                              setState(() => selectedEl.opacity = v),
                        ),
                      ),
                    ],
                    if (selectedEl is PdfTextElement &&
                        _editingElementId == selectedEl.id) ...[
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            selectedEl.bgColorHex =
                                selectedEl.bgColorHex == null ? 0xFFFFFFFF : null;
                          });
                        },
                        icon: Icon(
                          selectedEl.bgColorHex != null
                              ? Icons.layers_rounded
                              : Icons.layers_clear_rounded,
                          size: 16,
                        ),
                        label: Text(
                          selectedEl.bgColorHex != null ? 'White BG' : 'Clear BG',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _cancelInlineEdit,
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Cancel', style: TextStyle(fontSize: 11.5)),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _commitInlineEdit,
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('Done', style: TextStyle(fontSize: 11.5)),
                      ),
                    ] else if (selectedEl is PdfTextElement) ...[
                      TextButton.icon(
                        onPressed: () => _startInlineEdit(selectedEl),
                        icon: const Icon(Icons.edit_rounded, size: 16),
                        label: const Text('Edit'),
                      ),
                      TextButton.icon(
                        onPressed: () => _openTextStyleDialog(selectedEl),
                        icon: const Icon(Icons.tune_rounded, size: 16),
                        label: const Text('Style'),
                      ),
                    ] else if (selectedEl is PdfNoteElement)
                      TextButton.icon(
                        onPressed: _editSelectedElement,
                        icon: const Icon(Icons.edit_rounded, size: 16),
                        label: const Text('Edit'),
                      ),
                    TextButton.icon(
                      onPressed: _duplicateSelected,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy'),
                    ),
                    TextButton.icon(
                      onPressed: _deleteSelected,
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: scheme.error,
                      ),
                      label: Text(
                        'Delete',
                        style: TextStyle(color: scheme.error),
                      ),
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
                  key: ValueKey('ctx_tool_${_tool.name}'),
                  scrollDirection: Axis.horizontal,
                  children: [
                    if (_tool == _EditorTool.shape) ...[
                      for (final kind in PdfShapeKind.values
                          .where((k) => k != PdfShapeKind.redact))
                        Padding(
                          padding: const EdgeInsets.only(right: 6, top: 6, bottom: 6),
                          child: ChoiceChip(
                            label: Text(
                              kind.label,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: _activeShapeKind == kind,
                            onSelected: (_) =>
                                setState(() => _activeShapeKind = kind),
                          ),
                        ),
                      const VerticalDivider(width: 14),
                    ],
                    for (final c in (_tool == _EditorTool.highlight
                        ? const [
                            0xFFFEF08A,
                            0xFFBBF7D0,
                            0xFFBAE6FD,
                            0xFFFBCFE8,
                            0xFFFED7AA,
                            0xFFDDD6FE,
                          ]
                        : const [
                            0xFF0F172A,
                            0xFF1D4ED8,
                            0xFFDC2626,
                            0xFF15803D,
                            0xFF7C3AED,
                            0xFFEA580C,
                          ]))
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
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
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 90,
                        child: Slider(
                          value: _strokeWidth,
                          min: _tool == _EditorTool.highlight ? 8 : 1.5,
                          max: _tool == _EditorTool.highlight ? 28 : 12,
                          onChanged: (v) => setState(() => _strokeWidth = v),
                        ),
                      ),
                    ],
                    if (_tool == _EditorTool.highlight) ...[
                      Center(
                        child: Text(
                          '${(_highlightOpacity * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 82,
                        child: Slider(
                          value: _highlightOpacity,
                          min: 0.2,
                          max: 0.75,
                          onChanged: (v) =>
                              setState(() => _highlightOpacity = v),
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
              )
            else
              Container(
                height: 46,
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: scheme.primaryContainer.withValues(alpha: 0.35),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.edit_note_rounded,
                      size: 16,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        (!pg!.isNewPage && (_pageWords[pg.sourceIndex]?.isNotEmpty ?? false))
                            ? (pg.elements.isEmpty
                                ? 'Tap any word on the PDF to edit it directly — backspace or type like Word.'
                                : '${pg.elements.length} edit${pg.elements.length == 1 ? '' : 's'} • Tap any word to edit or double-tap blank space.')
                            : 'Double-tap the page or tap Add Text to write directly on this page.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Interactive Page Canvas
            Expanded(
              child: Container(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
                child: Center(
                  child: InteractiveViewer(
                    panEnabled: _tool == _EditorTool.select &&
                        _selectedElementId == null &&
                        _editingElementId == null,
                    scaleEnabled:
                        _tool == _EditorTool.select && _editingElementId == null,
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
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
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
                  Flexible(
                    child: MarqueeText(
                      'Page ${_currentPageIdx + 1}/${_pages.length}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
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
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _addNewPage,
                    icon: const Icon(Icons.note_add_rounded, size: 16),
                    label: const Text('Add Page', style: TextStyle(fontSize: 12)),
                  ),
                  IconButton(
                    tooltip: 'Rotate Page 90°',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    icon: const Icon(Icons.rotate_right_rounded, size: 19),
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

            // Bottom 2-Row Labeled Toolbar — every tool visible at a glance,
            // safely above the Android gesture bar / iOS home indicator.
            Material(
              color: Theme.of(context).cardTheme.color,
              child: Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: scheme.outlineVariant)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.text_fields_rounded,
                                label: 'Add Text',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: () => _addTextBox(),
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.find_replace_rounded,
                                label: 'Edit Text',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _openEditTextSheet,
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.font_download_outlined,
                                label: 'Font',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _pickQuickFont,
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.add_photo_alternate_rounded,
                                label: 'Image',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _insertImageFlow,
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.draw_rounded,
                                label: 'Sign',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _insertSignature,
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.auto_awesome_motion_rounded,
                                label: 'Pages',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _openPageManager,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.touch_app_rounded,
                                label: 'Select',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                isSelected: _tool == _EditorTool.select,
                                onPressed: () =>
                                    setState(() => _tool = _EditorTool.select),
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.brush_rounded,
                                label: 'Draw',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                isSelected: _tool == _EditorTool.draw,
                                onPressed: () => setState(() {
                                  _tool = _EditorTool.draw;
                                  _selectedElementId = null;
                                  if (_activeColorHex == 0xFFFEF08A) {
                                    _activeColorHex = 0xFF1D4ED8;
                                  }
                                }),
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.highlight_rounded,
                                label: 'Highlight',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                isSelected: _tool == _EditorTool.highlight,
                                onPressed: () => setState(() {
                                  _tool = _EditorTool.highlight;
                                  _selectedElementId = null;
                                  _activeColorHex = 0xFFFEF08A;
                                  _strokeWidth = 14;
                                }),
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.category_rounded,
                                label: 'Shape',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                isSelected: _tool == _EditorTool.shape,
                                onPressed: () => setState(() {
                                  _tool = _EditorTool.shape;
                                  _selectedElementId = null;
                                }),
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.approval_rounded,
                                label: 'Stamp',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _insertStamp,
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.visibility_off_rounded,
                                label: 'Redact',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                isSelected: _tool == _EditorTool.redact,
                                onPressed: () => setState(() {
                                  _tool = _EditorTool.redact;
                                  _selectedElementId = null;
                                }),
                              ),
                            ),
                            Expanded(
                              child: LabeledToolButton(
                                icon: Icons.sticky_note_2_rounded,
                                label: 'Note',
                                iconSize: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 4,
                                ),
                                onPressed: _insertNote,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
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
                onTapUp: _tool == _EditorTool.select
                    ? (d) {
                        if (_editingElementId != null) {
                          _commitInlineEdit();
                          return;
                        }
                        final nx = (d.localPosition.dx / cw).clamp(0.0, 1.0);
                        final ny = (d.localPosition.dy / ch).clamp(0.0, 1.0);
                        final hit = rot == 0
                            ? _hitTestPdfWord(Offset(nx, ny), pg, cw, ch)
                            : null;
                        if (hit != null) {
                          _lastEmptyTapAt = null;
                          _lastEmptyTapPos = null;
                          _editPdfWord(hit, nx);
                          return;
                        }
                        final now = DateTime.now();
                        final isDoubleTap = _lastEmptyTapAt != null &&
                            _lastEmptyTapPos != null &&
                            now.difference(_lastEmptyTapAt!).inMilliseconds < 380 &&
                            (d.localPosition - _lastEmptyTapPos!).distance < 28.0;
                        if (isDoubleTap) {
                          _lastEmptyTapAt = null;
                          _lastEmptyTapPos = null;
                          _createInlineTextAt(
                            Offset(nx.clamp(0.02, 0.96), ny.clamp(0.02, 0.96)),
                            whiteOut: false,
                          );
                        } else {
                          _lastEmptyTapAt = now;
                          _lastEmptyTapPos = d.localPosition;
                          setState(() => _selectedElementId = null);
                        }
                      }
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
                                opacity: isHl ? _highlightOpacity : 1.0,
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
                        activeStrokeOpacity: _tool == _EditorTool.highlight
                            ? _highlightOpacity
                            : 1.0,
                        dragStart: _shapeDragStart,
                        dragCurrent: _shapeDragCurrent,
                        dragKind: _tool == _EditorTool.redact
                            ? PdfShapeKind.redact
                            : _activeShapeKind,
                      ),
                    ),

                    // Persistent opaque cover patches for in-place PDF word edits
                    // (ensures shortened/deleted words never expose leftover original glyphs)
                    for (final el in pg.elements)
                      if (el is PdfTextElement && el.coverW != null)
                        Positioned(
                          left: el.x * cw,
                          top: el.y * ch,
                          width: (el.coverW! * cw).clamp(8.0, cw - el.x * cw),
                          height: ((el.coverH ?? el.h) * ch)
                              .clamp(8.0, ch - el.y * ch),
                          child: IgnorePointer(
                            child: ColoredBox(
                              color: Color(el.bgColorHex ?? 0xFFFFFFFF),
                            ),
                          ),
                        ),

                    // Interactive draggable/resizable overlay elements
                    for (final el in pg.elements)
                      if (el is! PdfDrawElement)
                        _buildOverlayWidget(el, cw, ch),

                    // Floating Done / Cancel pill directly in page Stack (100% hit-testable!)
                    if (_editingElementId != null && _tool == _EditorTool.select)
                      for (final el in pg.elements)
                        if (el is PdfTextElement && el.id == _editingElementId)
                          _buildInlineActionBar(el, cw, ch),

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

  double _measureInlineTextWidth(PdfTextElement el, double cw, TextStyle style) {
    final probe = el.text.isEmpty ? ' ' : el.text;
    final painter = TextPainter(
      text: TextSpan(text: probe, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final minCoverPx = (el.coverW ?? 0) * cw;
    // Leave room for the blinking caret + small breathing room.
    return math.max(minCoverPx, painter.width + 24.0);
  }

  Widget _buildInlineActionBar(PdfTextElement el, double cw, double ch) {
    final primary = Theme.of(context).colorScheme.primary;
    final boxLeft = el.x * cw;
    final boxTop = el.y * ch;
    final boxW = (el.w * cw).clamp(26.0, cw);
    const pillW = 104.0;
    const pillH = 26.0;
    final left = (boxLeft + boxW - pillW)
        .clamp(6.0, math.max(6.0, cw - pillW - 6.0))
        .toDouble();
    final top = (boxTop >= pillH + 6)
        ? (boxTop - pillH - 4)
        : (boxTop + (el.h * ch).clamp(28.0, 80.0) + 8)
            .clamp(6.0, math.max(6.0, ch - pillH - 6.0))
            .toDouble();

    return Positioned(
      left: left,
      top: top,
      width: pillW,
      height: pillH,
      child: Material(
        elevation: 6,
        color: primary,
        borderRadius: BorderRadius.circular(8),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(8),
                ),
                onTap: _commitInlineEdit,
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_rounded, size: 14, color: Colors.white),
                    SizedBox(width: 3),
                    Text(
                      'Done',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(width: 1, height: 14, color: Colors.white30),
            InkWell(
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(8),
              ),
              onTap: _cancelInlineEdit,
              child: const SizedBox(
                width: 28,
                height: pillH,
                child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverlayWidget(PdfOverlayElement el, double cw, double ch) {
    final isSelected = el.id == _selectedElementId && _tool == _EditorTool.select;
    final isEditing =
        el is PdfTextElement && el.id == _editingElementId && _tool == _EditorTool.select;
    final left = el.x * cw;
    final top = el.y * ch;
    var width = (el.w * cw).clamp(24.0, math.max(24.0, cw - left));
    final height = (el.h * ch).clamp(18.0, math.max(18.0, ch - top));
    final primary = Theme.of(context).colorScheme.primary;
    final isWordEl = el is PdfTextElement && el.isWordReplacement;

    Widget child;
    switch (el) {
      case PdfTextElement():
        final align = switch (el.textAlign) {
          'center' => TextAlign.center,
          'right' => TextAlign.right,
          _ => TextAlign.left,
        };
        final textStyle = TextStyle(
          fontFamily: OfficeFonts.byLabel(el.fontFamily).flutterFamily,
          fontSize: (el.fontSize * (cw / 595.28)).clamp(7.0, 56.0),
          color: Color(el.colorHex),
          fontWeight: el.bold ? FontWeight.w700 : FontWeight.w400,
          fontStyle: el.italic ? FontStyle.italic : FontStyle.normal,
          decoration:
              el.underline ? TextDecoration.underline : TextDecoration.none,
          height: 1.12,
        );
        if (isEditing && el.isWordReplacement) {
          final desired = _measureInlineTextWidth(el, cw, textStyle);
          width = desired.clamp(width, math.max(width, cw - left - 2));
        } else if (!isEditing && el.isWordReplacement) {
          final desired = _measureInlineTextWidth(el, cw, textStyle);
          width = math.max(
            (el.coverW ?? 0) * cw,
            math.min(desired, cw - left),
          ).clamp(12.0, math.max(12.0, cw - left));
        }
        child = Container(
          width: double.infinity,
          constraints: el.isWordReplacement
              ? BoxConstraints(minHeight: ((el.coverH ?? el.h) * ch).clamp(14.0, ch))
              : null,
          padding: el.isWordReplacement
              ? const EdgeInsets.symmetric(horizontal: 1, vertical: 0)
              : const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            color: el.bgColorHex != null
                ? Color(el.bgColorHex!)
                : (isEditing ? Colors.white.withValues(alpha: 0.94) : null),
            border: el.borderColorHex != null
                ? Border.all(color: Color(el.borderColorHex!), width: 1.2)
                : null,
          ),
          child: isEditing
              ? TextField(
                  controller: _inlineTextCtrl,
                  focusNode: _inlineFocusNode,
                  autofocus: true,
                  showCursor: true,
                  cursorWidth: 2.0,
                  cursorColor: primary,
                  maxLines: el.isWordReplacement ? 1 : null,
                  minLines: 1,
                  textAlign: align,
                  textInputAction: el.isWordReplacement
                      ? TextInputAction.done
                      : TextInputAction.newline,
                  style: textStyle,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                    hintText: el.isWordReplacement ? '' : 'Type text...',
                    hintStyle: const TextStyle(color: Colors.black38),
                  ),
                  onSubmitted: el.isWordReplacement ? (_) => _commitInlineEdit() : null,
                  onChanged: (v) {
                    el.text = v;
                    if (el.isWordReplacement) {
                      final nextW =
                          (_measureInlineTextWidth(el, cw, textStyle) / cw)
                              .clamp(el.coverW ?? 0.04, 1.0 - el.x);
                      if ((nextW - el.w).abs() > 0.004) {
                        setState(() => el.w = nextW);
                      }
                    }
                  },
                )
              : Text(
                  el.text,
                  textAlign: align,
                  style: textStyle,
                ),
        );
      case PdfImageElement():
        final img = Image.memory(el.bytes, fit: BoxFit.contain);
        child = el.opacity < 0.99
            ? Opacity(opacity: el.opacity.clamp(0.1, 1.0), child: img)
            : img;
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
      width: (isSelected ? (width + 12).clamp(36.0, math.max(36.0, cw - left)) : width).toDouble(),
      height: el is PdfTextElement
          ? null
          : (isSelected ? (height + 12).clamp(32.0, math.max(32.0, ch - top)) : height).toDouble(),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: _tool == _EditorTool.select && !isEditing
            ? (details) {
                if (_editingElementId != null && _editingElementId != el.id) {
                  _commitInlineEdit();
                }
                if (el is PdfTextElement && (isSelected || el.isWordReplacement)) {
                  final tapNormX = el.x + (details.localPosition.dx / cw);
                  final offset = _charOffsetForTap(
                    el.text,
                    el.x,
                    math.max(el.w, width / cw),
                    tapNormX,
                  );
                  _startInlineEdit(el, initialCursorOffset: offset);
                } else {
                  setState(() => _selectedElementId = el.id);
                }
              }
            : null,
        onDoubleTap: _tool == _EditorTool.select &&
                !isEditing &&
                !isWordEl &&
                !(isSelected && el is PdfTextElement)
            ? () {
                setState(() => _selectedElementId = el.id);
                _editSelectedElement();
              }
            : null,
        onPanStart: _tool == _EditorTool.select && !isEditing && !isWordEl
            ? (_) {
                if (_editingElementId != null) _commitInlineEdit();
                _pushUndoSnapshot();
                setState(() => _selectedElementId = el.id);
              }
            : null,
        onPanUpdate: _tool == _EditorTool.select && !isEditing && !isWordEl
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
            Padding(
              padding: EdgeInsets.only(
                right: isSelected && !isWordEl ? 12 : (isEditing ? 2 : 0),
                bottom: isSelected && !isWordEl ? 12 : 0,
              ),
              child: Container(
                decoration: isSelected
                    ? BoxDecoration(
                        border: Border.all(
                          color: primary,
                          width: isEditing ? 1.5 : 1.3,
                        ),
                        borderRadius: BorderRadius.circular(2),
                      )
                    : null,
                child: child,
              ),
            ),
            if (isSelected && !isWordEl)
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => _pushUndoSnapshot(),
                  onPanUpdate: (d) {
                    setState(() {
                      el.w = (el.w + d.delta.dx / cw).clamp(0.06, 1.0 - el.x);
                      el.h = (el.h + d.delta.dy / ch).clamp(0.03, 1.0 - el.y);
                    });
                  },
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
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
  final double activeStrokeOpacity;
  final Offset? dragStart;
  final Offset? dragCurrent;
  final PdfShapeKind dragKind;

  _VectorLayerPainter({
    required this.elements,
    required this.activeStroke,
    required this.activeStrokeColor,
    required this.activeStrokeWidth,
    required this.activeStrokeOpacity,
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
        case PdfShapeKind.roundedRect:
          final r = math.min(12.0, math.min(rect.width, rect.height) / 4);
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(r)),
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
        case PdfShapeKind.filledCircle:
          canvas.drawOval(
            rect,
            Paint()..color = color.withValues(alpha: 0.38),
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
        case PdfShapeKind.doubleArrow:
          final p = Paint()
            ..color = color
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(rect.topLeft, rect.bottomRight, p);
          final angle = math.atan2(
            rect.bottomRight.dy - rect.topLeft.dy,
            rect.bottomRight.dx - rect.topLeft.dx,
          );
          const head = 11.0;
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
          canvas.drawLine(
            rect.topLeft,
            Offset(
              rect.topLeft.dx + head * math.cos(angle - math.pi / 6),
              rect.topLeft.dy + head * math.sin(angle - math.pi / 6),
            ),
            p,
          );
          canvas.drawLine(
            rect.topLeft,
            Offset(
              rect.topLeft.dx + head * math.cos(angle + math.pi / 6),
              rect.topLeft.dy + head * math.sin(angle + math.pi / 6),
            ),
            p,
          );
        case PdfShapeKind.check:
          final path = Path()
            ..moveTo(rect.left + rect.width * 0.12, rect.top + rect.height * 0.55)
            ..lineTo(rect.left + rect.width * 0.42, rect.top + rect.height * 0.86)
            ..lineTo(rect.left + rect.width * 0.88, rect.top + rect.height * 0.14);
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..strokeWidth = strokeW + 1.2
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..style = PaintingStyle.stroke,
          );
        case PdfShapeKind.cross:
          final p = Paint()
            ..color = color
            ..strokeWidth = strokeW + 0.8
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(
            Offset(rect.left + rect.width * 0.15, rect.top + rect.height * 0.15),
            Offset(rect.left + rect.width * 0.85, rect.top + rect.height * 0.85),
            p,
          );
          canvas.drawLine(
            Offset(rect.left + rect.width * 0.85, rect.top + rect.height * 0.15),
            Offset(rect.left + rect.width * 0.15, rect.top + rect.height * 0.85),
            p,
          );
        case PdfShapeKind.star:
          final cx = rect.center.dx;
          final cy = rect.center.dy;
          final outerR = math.min(rect.width, rect.height) * 0.48;
          final innerR = outerR * 0.42;
          final path = Path();
          for (var k = 0; k < 10; k++) {
            final r = k.isEven ? outerR : innerR;
            final a = -math.pi / 2 + k * math.pi / 5;
            final pt = Offset(cx + r * math.cos(a), cy + r * math.sin(a));
            if (k == 0) {
              path.moveTo(pt.dx, pt.dy);
            } else {
              path.lineTo(pt.dx, pt.dy);
            }
          }
          path.close();
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..strokeWidth = strokeW
              ..strokeJoin = StrokeJoin.round
              ..style = PaintingStyle.stroke,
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
        activeStrokeOpacity,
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
