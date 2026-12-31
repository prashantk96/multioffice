import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/background_remover_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/services/person_segmentation_service.dart';
import '../../../core/services/share_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

enum _CanvasInteraction { move, pickColor, erase, restore }

/// Full offline Image Background Remover & Backdrop Replacement Studio:
/// - Smart Auto border flood-fill, Tap-Color key, Green Screen mode
/// - Manual Erase & Restore touch-up brush with Undo
/// - Solid colors (White, Red, Green, Blue, Custom), Gradients,
///   bundled Landscape & Apartment photo scenes, and Custom Photo backdrop
/// - Bokeh blur, drop shadow, subject scale & drag positioning
class BackgroundRemoverView extends StatefulWidget {
  const BackgroundRemoverView({super.key});

  @override
  State<BackgroundRemoverView> createState() => _BackgroundRemoverViewState();
}

class _BackgroundRemoverViewState extends State<BackgroundRemoverView> {
  final _filesCtrl = Get.find<FileManagerController>();
  final _imagePicker = ImagePicker();

  String _fileName = 'photo.png';
  Uint8List? _sourceBytes;
  BgCutoutData? _cutout;
  Uint8List? _cutoutPreviewPng;
  final List<Uint8List> _maskUndoStack = [];

  // Cached ML Kit AI Subject/Person confidence mask for instant slider updates
  int _workingW = 0;
  int _workingH = 0;
  Uint8List? _workingRgb;
  Float32List? _aiConfidenceMask;
  bool _usedAiMask = false;
  String _aiEngineLabel = 'AI Subject';
  bool _rebuildingMask = false;
  bool _rebuildQueued = false;

  // Removal settings
  BgRemovalMode _removalMode = BgRemovalMode.aiPerson;
  double _tolerance = 42;
  int _feather = 1;
  int _edgeTrim = 0; // -3 (shave halo) .. +3 (restore hair)
  bool _refineHair = true;
  bool _removeInteriorGaps = true;
  bool _connectedOnly = false;
  int? _pickedColorHex;

  // Backdrop settings
  BgCategory _selectedCategory = BgCategory.solid;
  BgBackdropPreset _selectedPreset = BgBackdropPreset.transparentPreset;
  int _customSolidHex = 0xFFFFFFFF;
  Uint8List? _customBgBytes;
  bool _usingCustomBg = false;

  // Composition / Style settings
  double _bgBlur = 0;
  bool _dropShadow = false;
  double _subjectScale = 1.0;
  double _offsetX = 0.0;
  double _offsetY = 0.0;
  bool _exportAsJpg = false;

  // Interactive UI state
  int _bottomTab = 0; // 0 = Background, 1 = Cutout, 2 = Style
  _CanvasInteraction _interaction = _CanvasInteraction.move;
  double _brushRadius = 0.05;
  bool _showOriginal = false;
  bool _busy = false;
  Offset? _brushCursorNorm;
  FileItem? _lastSaved;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _loadWorkspaceFile(args['file'] as FileItem);
    }
  }

  Future<void> _loadWorkspaceFile(FileItem item) async {
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      await _setSourceImage(item.name, bytes);
    } catch (e) {
      Get.snackbar('Image Error', e.toString());
    }
  }

  Future<void> _pickSourceImage(String source) async {
    Uint8List? bytes;
    String? name;
    try {
      if (source == 'gallery') {
        final x = await _imagePicker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 95,
        );
        if (x != null) {
          bytes = await x.readAsBytes();
          name = x.name;
        }
      } else if (source == 'camera') {
        final x = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 95,
        );
        if (x != null) {
          bytes = await x.readAsBytes();
          name = x.name;
        }
      } else {
        final pf = await FilePicker.pickFile(
          type: FileType.image,
          dialogTitle: 'Select Image to Remove Background',
        );
        if (pf != null) {
          bytes = await pf.readAsBytes();
          name = pf.name;
        }
      }
    } catch (e) {
      Get.snackbar('Image Error', e.toString());
      return;
    }
    if (bytes == null || bytes.isEmpty) return;
    await _setSourceImage(name ?? 'photo.png', bytes);
  }

  Future<void> _showOpenSourceSheet() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Choose Image',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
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
    if (choice != null && mounted) {
      await _pickSourceImage(choice);
    }
  }

  Future<void> _pickCustomBackground(String source) async {
    Uint8List? bytes;
    try {
      if (source == 'gallery') {
        final x = await _imagePicker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 90,
        );
        if (x != null) bytes = await x.readAsBytes();
      } else if (source == 'camera') {
        final x = await _imagePicker.pickImage(
          source: ImageSource.camera,
          imageQuality: 90,
        );
        if (x != null) bytes = await x.readAsBytes();
      } else {
        final pf = await FilePicker.pickFile(
          type: FileType.image,
          dialogTitle: 'Choose Background Photo',
        );
        if (pf != null) bytes = await pf.readAsBytes();
      }
    } catch (e) {
      Get.snackbar('Background Error', e.toString());
      return;
    }
    if (bytes == null || bytes.isEmpty || !mounted) return;
    setState(() {
      _customBgBytes = bytes;
      _usingCustomBg = true;
      _exportAsJpg = true;
    });
  }

  Future<void> _setSourceImage(String name, Uint8List bytes) async {
    setState(() {
      _fileName = name;
      _sourceBytes = bytes;
      _cutout = null;
      _cutoutPreviewPng = null;
      _workingRgb = null;
      _aiConfidenceMask = null;
      _usedAiMask = false;
      _maskUndoStack.clear();
      _showOriginal = false;
      _offsetX = 0;
      _offsetY = 0;
      _subjectScale = 1.0;
      _lastSaved = null;
      _interaction = _CanvasInteraction.move;
    });
    await _runRemoval();
  }

  Future<void> _rebuildFromCachedAiMask() async {
    final mask = _aiConfidenceMask;
    final rgb = _workingRgb;
    if (mask == null || rgb == null || _workingW <= 0 || _workingH <= 0) return;

    if (_rebuildingMask) {
      _rebuildQueued = true;
      return;
    }

    _rebuildingMask = true;
    try {
      final result =
          await BackgroundRemoverEngine.buildCutoutFromConfidenceMaskAsync(
        width: _workingW,
        height: _workingH,
        rgbBytes: rgb,
        confidences: mask,
        sensitivity: _tolerance,
        featherRadius: _feather,
        edgeTrim: _edgeTrim,
        refineHair: _refineHair,
      );
      final preview = BackgroundRemoverEngine.encodeCutoutPreviewPng(result);
      if (!mounted) return;
      setState(() {
        _cutout = result;
        _cutoutPreviewPng = preview;
        _usedAiMask = true;
        _maskUndoStack.clear();
      });
    } finally {
      _rebuildingMask = false;
      if (_rebuildQueued && mounted) {
        _rebuildQueued = false;
        _rebuildFromCachedAiMask();
      }
    }
  }

  Future<void> _runRemoval() async {
    final src = _sourceBytes;
    if (src == null) return;
    setState(() => _busy = true);
    try {
      if (_removalMode == BgRemovalMode.aiPerson) {
        // Fast path: re-threshold cached ML Kit mask on isolate without re-running model.
        if (_aiConfidenceMask != null && _workingRgb != null) {
          await _rebuildFromCachedAiMask();
          return;
        }

        if (_workingRgb == null) {
          final working = await BackgroundRemoverEngine.decodeWorkingRgb(src);
          _workingW = working.width;
          _workingH = working.height;
          _workingRgb = working.rgbBytes;
        }

        final aiRes = await PersonSegmentationService.segmentSubjectMask(
          width: _workingW,
          height: _workingH,
          rgbBytes: _workingRgb!,
        );
        if (!mounted) return;

        if (aiRes != null) {
          _aiConfidenceMask = aiRes.confidences;
          _aiEngineLabel = aiRes.engineLabel;
          await _rebuildFromCachedAiMask();
          if (aiRes.fallbackNote != null && mounted) {
            Get.snackbar('Using Offline AI', aiRes.fallbackNote!);
          }
          return;
        }

        // Graceful fallback when running on desktop/web or when no subject is found.
        if (PersonSegmentationService.isSupported) {
          Get.snackbar(
            'No Subject Detected',
            'Switched to Smart Auto color removal. Try Tap Color or Erase brush for fine edits.',
          );
        }
      }

      final result = await BackgroundRemoverEngine.removeBackground(
        BgRemoveRequest(
          bytes: src,
          mode: _removalMode == BgRemovalMode.aiPerson
              ? BgRemovalMode.autoBorder
              : _removalMode,
          tolerance: _tolerance,
          featherRadius: _feather,
          removeInteriorGaps: _removeInteriorGaps,
          targetColorHex: _pickedColorHex,
          connectedOnly: _connectedOnly,
        ),
      );
      final preview = BackgroundRemoverEngine.encodeCutoutPreviewPng(result);
      if (!mounted) return;
      setState(() {
        _cutout = result;
        _cutoutPreviewPng = preview;
        _usedAiMask = false;
        _maskUndoStack.clear();
      });
    } catch (e) {
      Get.snackbar('Background Removal Failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pushMaskUndo() {
    final c = _cutout;
    if (c == null) return;
    _maskUndoStack.add(Uint8List.fromList(c.alphaMask));
    if (_maskUndoStack.length > 15) _maskUndoStack.removeAt(0);
  }

  void _undoMask() {
    final c = _cutout;
    if (c == null || _maskUndoStack.isEmpty) return;
    final prev = _maskUndoStack.removeLast();
    c.alphaMask.setAll(0, prev);
    final preview = BackgroundRemoverEngine.encodeCutoutPreviewPng(c);
    setState(() => _cutoutPreviewPng = preview);
  }

  void _applyBrushPoint(double nx, double ny) {
    final c = _cutout;
    if (c == null) return;
    BackgroundRemoverEngine.applyBrush(
      c.alphaMask,
      c.width,
      c.height,
      nx: nx,
      ny: ny,
      radiusNorm: _brushRadius,
      erase: _interaction == _CanvasInteraction.erase,
    );
  }

  void _commitBrushPreview() {
    final c = _cutout;
    if (c == null) return;
    final preview = BackgroundRemoverEngine.encodeCutoutPreviewPng(c);
    setState(() {
      _cutoutPreviewPng = preview;
      _brushCursorNorm = null;
    });
  }

  Future<void> _showCustomColorDialog() async {
    var r = (_customSolidHex >> 16) & 0xFF;
    var g = (_customSolidHex >> 8) & 0xFF;
    var b = _customSolidHex & 0xFF;
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Custom Background Color'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                height: 64,
                decoration: BoxDecoration(
                  color: Color.fromARGB(255, r, g, b),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.black12),
                ),
              ),
              const SizedBox(height: 12),
              _colorChannelSlider('R', r, Colors.red, (v) => setDlg(() => r = v)),
              _colorChannelSlider('G', g, Colors.green, (v) => setDlg(() => g = v)),
              _colorChannelSlider('B', b, Colors.blue, (v) => setDlg(() => b = v)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx)
                  .pop(0xFF000000 | (r << 16) | (g << 8) | b),
              child: const Text('Use Color'),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _customSolidHex = chosen;
        _usingCustomBg = false;
        _selectedPreset = BgBackdropPreset(
          id: 'custom_solid',
          label: 'Custom',
          category: BgCategory.solid,
          kind: BgReplacementKind.solid,
          colorHex: chosen,
        );
      });
    }
  }

  Widget _colorChannelSlider(
    String label,
    int value,
    Color active,
    ValueChanged<int> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 18,
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 0,
            max: 255,
            activeColor: active,
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        SizedBox(
          width: 32,
          child: Text(
            '$value',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Future<FileItem?> _exportInternal({required String actionLabel}) async {
    final c = _cutout;
    if (c == null) return null;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: actionLabel,
    );
    if (!allowed || !mounted) return null;

    setState(() => _busy = true);
    try {
      BgReplacementKind kind;
      Uint8List? bgImageBytes;
      int? solidHex;
      List<int>? gradHexes;
      if (_usingCustomBg && _customBgBytes != null) {
        kind = BgReplacementKind.customImage;
        bgImageBytes = _customBgBytes;
      } else {
        kind = _selectedPreset.kind;
        solidHex = _selectedPreset.colorHex;
        gradHexes = _selectedPreset.gradientHexes;
        if (kind == BgReplacementKind.assetImage &&
            _selectedPreset.assetPath != null) {
          final data = await rootBundle.load(_selectedPreset.assetPath!);
          bgImageBytes = data.buffer.asUint8List();
        }
      }

      final asJpg = kind != BgReplacementKind.transparent && _exportAsJpg;
      final res = await BackgroundRemoverEngine.compose(
        BgComposeRequest(
          width: c.width,
          height: c.height,
          rgbBytes: c.rgbBytes,
          alphaMask: c.alphaMask,
          spillRgb: c.removedRgb,
          kind: kind,
          solidColorHex: solidHex,
          gradientHexes: gradHexes,
          backgroundImageBytes: bgImageBytes,
          backgroundBlurRadius: _bgBlur.round(),
          addDropShadow: _dropShadow,
          subjectScale: _subjectScale,
          offsetXNorm: _offsetX,
          offsetYNorm: _offsetY,
          outputAsJpg: asJpg,
        ),
      );

      final base = _fileName.split('.').first;
      final ext = asJpg ? 'jpg' : 'png';
      final suffix = _usingCustomBg ? 'custom' : _selectedPreset.id;
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: res.bytes,
        filename: 'BgRemoved_${base}_$suffix.$ext',
        folder: 'Background Remover',
        tags: const ['image', 'background-removed'],
      );
      if (mounted) {
        setState(() => _lastSaved = saved);
      }
      Get.snackbar(
        'Image Saved',
        '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
      );
      return saved;
    } catch (e) {
      Get.snackbar('Export Failed', e.toString());
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveAndShare() async {
    final saved = await _exportInternal(actionLabel: 'Share Edited Image');
    if (saved != null && mounted) {
      await ShareService.shareFile(
        saved.path,
        text: saved.name,
        context: context,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = _sourceBytes != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Background Remover',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          LabeledToolButton(
            icon: Icons.add_photo_alternate_rounded,
            label: 'Open',
            onPressed: _showOpenSourceSheet,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          if (hasImage && _cutout != null) ...[
            LabeledToolButton(
              icon: _showOriginal
                  ? Icons.compare_rounded
                  : Icons.visibility_rounded,
              label: _showOriginal ? 'After' : 'Before',
              isSelected: _showOriginal,
              onPressed: () => setState(() => _showOriginal = !_showOriginal),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
            LabeledToolButton(
              icon: Icons.save_rounded,
              label: 'Save',
              iconColor: scheme.primary,
              onPressed: _busy
                  ? null
                  : () => _exportInternal(actionLabel: 'Save Background Edit'),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
            LabeledToolButton(
              icon: Icons.share_rounded,
              label: 'Share',
              onPressed: _busy ? null : _saveAndShare,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (!hasImage)
            Expanded(child: _buildWelcomeState(scheme))
          else ...[
            // Live Canvas Preview
            Expanded(child: _buildCanvasArea(scheme)),

            // Bottom Control Panel (Backgrounds / Cutout / Style)
            _buildBottomStudioPanel(scheme),
          ],
        ],
      ),
    );
  }

  Widget _buildWelcomeState(ColorScheme scheme) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: const Color(0xFF7C3AED).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(
                Icons.auto_fix_high_rounded,
                color: Color(0xFF7C3AED),
                size: 42,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Image Background Remover',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Remove backgrounds offline and replace with transparent PNG, white, red, green, blue, gradients, landscapes, apartments, or your own photo.',
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => _pickSourceImage('gallery'),
                  icon: const Icon(Icons.photo_library_rounded),
                  label: const Text('Gallery'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _pickSourceImage('camera'),
                  icon: const Icon(Icons.camera_alt_rounded),
                  label: const Text('Camera'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickSourceImage('file'),
                  icon: const Icon(Icons.upload_file_rounded),
                  label: const Text('Choose File'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '100% on-device & private • ML Kit HD Subject & offline AI Selfie + Smart Auto, Tap-Color, Green Screen & Erase/Restore brush',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvasArea(ColorScheme scheme) {
    final c = _cutout;
    final aspect = (c != null && c.height > 0) ? c.width / c.height : 3 / 4;

    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          // Top compact status pill
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                if (c != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_usedAiMask ? '$_aiEngineLabel • ' : ''}${c.removedPercent.round()}% removed • ${_interactionLabel()}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const Spacer(),
                if (_maskUndoStack.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _undoMask,
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: const Text('Undo', style: TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: aspect.clamp(0.45, 2.2),
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final cw = constraints.maxWidth;
                    final ch = constraints.maxHeight;

                    return ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: _interaction == _CanvasInteraction.pickColor && c != null
                            ? (d) async {
                                final nx = (d.localPosition.dx / cw).clamp(0.0, 1.0);
                                final ny = (d.localPosition.dy / ch).clamp(0.0, 1.0);
                                final sampled =
                                    BackgroundRemoverEngine.sampleColorAt(c, nx, ny);
                                setState(() {
                                  _pickedColorHex = sampled;
                                  _removalMode = BgRemovalMode.colorKey;
                                });
                                await _runRemoval();
                              }
                            : null,
                        onPanStart: (d) {
                          if (_interaction == _CanvasInteraction.erase ||
                              _interaction == _CanvasInteraction.restore) {
                            _pushMaskUndo();
                            final nx = (d.localPosition.dx / cw).clamp(0.0, 1.0);
                            final ny = (d.localPosition.dy / ch).clamp(0.0, 1.0);
                            _applyBrushPoint(nx, ny);
                            setState(() => _brushCursorNorm = Offset(nx, ny));
                          }
                        },
                        onPanUpdate: (d) {
                          if (_interaction == _CanvasInteraction.move &&
                              !_showOriginal) {
                            setState(() {
                              _offsetX = (_offsetX + d.delta.dx / cw).clamp(-0.5, 0.5);
                              _offsetY = (_offsetY + d.delta.dy / ch).clamp(-0.5, 0.5);
                            });
                          } else if (_interaction == _CanvasInteraction.erase ||
                              _interaction == _CanvasInteraction.restore) {
                            final nx = (d.localPosition.dx / cw).clamp(0.0, 1.0);
                            final ny = (d.localPosition.dy / ch).clamp(0.0, 1.0);
                            _applyBrushPoint(nx, ny);
                            setState(() => _brushCursorNorm = Offset(nx, ny));
                          }
                        },
                        onPanEnd: (_) {
                          if (_interaction == _CanvasInteraction.erase ||
                              _interaction == _CanvasInteraction.restore) {
                            _commitBrushPreview();
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Background layer (checkered grid, color, gradient, scene, custom photo)
                            if (_showOriginal)
                              Image.memory(_sourceBytes!, fit: BoxFit.cover)
                            else ...[
                              _buildBackgroundLayer(),
                              // 2. Subject cutout with live drag offset & scale
                              if (_cutoutPreviewPng != null)
                                Transform.translate(
                                  offset: Offset(_offsetX * cw, _offsetY * ch),
                                  child: Transform.scale(
                                    scale: _subjectScale,
                                    child: Container(
                                      decoration: _dropShadow &&
                                              !(_selectedPreset.kind ==
                                                      BgReplacementKind.transparent &&
                                                  !_usingCustomBg)
                                          ? BoxDecoration(
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.25),
                                                  blurRadius: 18,
                                                  offset: const Offset(6, 10),
                                                ),
                                              ],
                                            )
                                          : null,
                                      child: Image.memory(
                                        _cutoutPreviewPng!,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  ),
                                ),
                            ],

                            // 3. Brush preview circle when erasing/restoring
                            if (_brushCursorNorm != null &&
                                (_interaction == _CanvasInteraction.erase ||
                                    _interaction == _CanvasInteraction.restore))
                              CustomPaint(
                                painter: _BrushCursorPainter(
                                  center: Offset(
                                    _brushCursorNorm!.dx * cw,
                                    _brushCursorNorm!.dy * ch,
                                  ),
                                  radius: _brushRadius * (cw < ch ? cw : ch),
                                  isErase:
                                      _interaction == _CanvasInteraction.erase,
                                ),
                              ),

                            if (_lastSaved != null)
                              Positioned(
                                left: 8,
                                bottom: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Saved: ${_lastSaved!.name}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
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
            ),
          ),
        ],
      ),
    );
  }

  String _interactionLabel() => switch (_interaction) {
        _CanvasInteraction.move => 'Drag to move',
        _CanvasInteraction.pickColor => 'Tap bg color',
        _CanvasInteraction.erase => 'Erase brush',
        _CanvasInteraction.restore => 'Restore brush',
      };

  Widget _buildBackgroundLayer() {
    Widget bg;
    if (_usingCustomBg && _customBgBytes != null) {
      bg = Image.memory(_customBgBytes!, fit: BoxFit.cover);
    } else {
      switch (_selectedPreset.kind) {
        case BgReplacementKind.transparent:
          return CustomPaint(painter: _CheckerboardPainter());
        case BgReplacementKind.solid:
          return Container(color: Color(_selectedPreset.colorHex ?? 0xFFFFFFFF));
        case BgReplacementKind.gradient:
          final stops = _selectedPreset.gradientHexes ??
              const [0xFFF8FAFC, 0xFFCBD5E1];
          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: stops.map(Color.new).toList(),
              ),
            ),
          );
        case BgReplacementKind.assetImage:
          bg = Image.asset(
            _selectedPreset.assetPath!,
            fit: BoxFit.cover,
          );
        case BgReplacementKind.customImage:
          bg = Container(color: Colors.white);
      }
    }

    if (_bgBlur > 0.2) {
      return ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: _bgBlur, sigmaY: _bgBlur),
        child: bg,
      );
    }
    return bg;
  }

  Widget _buildBottomStudioPanel(ColorScheme scheme) {
    return Material(
      color: Theme.of(context).cardTheme.color,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Active tab content
              SizedBox(
                height: _bottomTab == 1 ? 232 : 158,
                child: switch (_bottomTab) {
                  0 => _buildBackgroundTab(scheme),
                  1 => _buildCutoutTab(scheme),
                  _ => _buildStyleTab(scheme),
                },
              ),
              const Divider(height: 1),
              // 3 clearly labeled studio tabs
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: LabeledToolButton(
                        icon: Icons.wallpaper_rounded,
                        label: 'Background',
                        isSelected: _bottomTab == 0,
                        onPressed: () => setState(() {
                          _bottomTab = 0;
                          _interaction = _CanvasInteraction.move;
                        }),
                      ),
                    ),
                    Expanded(
                      child: LabeledToolButton(
                        icon: Icons.content_cut_rounded,
                        label: 'Cutout & Brush',
                        isSelected: _bottomTab == 1,
                        onPressed: () => setState(() => _bottomTab = 1),
                      ),
                    ),
                    Expanded(
                      child: LabeledToolButton(
                        icon: Icons.tune_rounded,
                        label: 'Blur & Size',
                        isSelected: _bottomTab == 2,
                        onPressed: () => setState(() {
                          _bottomTab = 2;
                          _interaction = _CanvasInteraction.move;
                        }),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBackgroundTab(ColorScheme scheme) {
    final presets = BgBackdropPreset.byCategory(_selectedCategory);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Category pills
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            children: [
              for (final cat in BgCategory.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(cat.label, style: const TextStyle(fontSize: 11.5)),
                    selected: !_usingCustomBg && _selectedCategory == cat,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() {
                      _selectedCategory = cat;
                    }),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  avatar: const Icon(Icons.add_photo_alternate_rounded, size: 15),
                  label: const Text('My Photo', style: TextStyle(fontSize: 11.5)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    final src = await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.photo_library_rounded),
                              title: const Text('Background from Gallery'),
                              onTap: () => Navigator.of(ctx).pop('gallery'),
                            ),
                            ListTile(
                              leading: const Icon(Icons.camera_alt_rounded),
                              title: const Text('Take Background Photo'),
                              onTap: () => Navigator.of(ctx).pop('camera'),
                            ),
                            ListTile(
                              leading: const Icon(Icons.upload_file_rounded),
                              title: const Text('Choose Background File'),
                              onTap: () => Navigator.of(ctx).pop('file'),
                            ),
                          ],
                        ),
                      ),
                    );
                    if (src != null) await _pickCustomBackground(src);
                  },
                ),
              ),
              if (_selectedCategory == BgCategory.solid)
                ActionChip(
                  avatar: const Icon(Icons.color_lens_rounded, size: 15),
                  label: const Text('Custom', style: TextStyle(fontSize: 11.5)),
                  visualDensity: VisualDensity.compact,
                  onPressed: _showCustomColorDialog,
                ),
            ],
          ),
        ),
        // Thumbnail swatch row
        Expanded(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            itemCount: presets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final preset = presets[i];
              final isSelected =
                  !_usingCustomBg && _selectedPreset.id == preset.id;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() {
                  _usingCustomBg = false;
                  _selectedPreset = preset;
                  _exportAsJpg = preset.kind != BgReplacementKind.transparent;
                }),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68,
                      height: 76,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: isSelected ? 3 : 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: _buildPresetThumbnail(preset),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      width: 72,
                      child: Text(
                        preset.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: isSelected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPresetThumbnail(BgBackdropPreset preset) {
    switch (preset.kind) {
      case BgReplacementKind.transparent:
        return CustomPaint(painter: _CheckerboardPainter());
      case BgReplacementKind.solid:
        return Container(color: Color(preset.colorHex ?? 0xFFFFFFFF));
      case BgReplacementKind.gradient:
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: (preset.gradientHexes ?? const [0xFFFFFFFF, 0xFFCBD5E1])
                  .map(Color.new)
                  .toList(),
            ),
          ),
        );
      case BgReplacementKind.assetImage:
        return Image.asset(preset.assetPath!, fit: BoxFit.cover);
      case BgReplacementKind.customImage:
        return const Icon(Icons.image_rounded);
    }
  }

  Widget _buildCutoutTab(ColorScheme scheme) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      children: [
        // Removal mode + apply
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final mode in BgRemovalMode.values)
              ChoiceChip(
                label: Text(mode.label, style: const TextStyle(fontSize: 11)),
                selected: _removalMode == mode,
                visualDensity: VisualDensity.compact,
                onSelected: (_) async {
                  setState(() {
                    _removalMode = mode;
                    _interaction = mode == BgRemovalMode.colorKey
                        ? _CanvasInteraction.pickColor
                        : _CanvasInteraction.move;
                  });
                  if (mode != BgRemovalMode.colorKey) await _runRemoval();
                },
              ),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: _busy ? null : _runRemoval,
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: const Text('Apply', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Text(
              _removalMode == BgRemovalMode.aiPerson
                  ? 'Subject Fit'
                  : 'Sensitivity',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
            Expanded(
              child: Slider(
                value: _tolerance,
                min: 8,
                max: 85,
                onChanged: (v) {
                  setState(() => _tolerance = v);
                  if (_removalMode == BgRemovalMode.aiPerson &&
                      _aiConfidenceMask != null) {
                    _rebuildFromCachedAiMask();
                  }
                },
                onChangeEnd: (_) {
                  if (_removalMode != BgRemovalMode.aiPerson ||
                      _aiConfidenceMask == null) {
                    _runRemoval();
                  }
                },
              ),
            ),
            Text('${_tolerance.round()}', style: const TextStyle(fontSize: 11.5)),
            const SizedBox(width: 8),
            const Text('Edge', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
            SizedBox(
              width: 72,
              child: Slider(
                value: _feather.toDouble(),
                min: 0,
                max: 4,
                divisions: 4,
                onChanged: (v) {
                  setState(() => _feather = v.round());
                  if (_removalMode == BgRemovalMode.aiPerson &&
                      _aiConfidenceMask != null) {
                    _rebuildFromCachedAiMask();
                  }
                },
                onChangeEnd: (_) {
                  if (_removalMode != BgRemovalMode.aiPerson ||
                      _aiConfidenceMask == null) {
                    _runRemoval();
                  }
                },
              ),
            ),
          ],
        ),
        if (_removalMode == BgRemovalMode.aiPerson) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _cutoutPresetChip('Balanced', sens: 42, trim: 0, edge: 1, hair: true),
                const SizedBox(width: 6),
                _cutoutPresetChip('Fine Hair', sens: 60, trim: 0, edge: 0, hair: true),
                const SizedBox(width: 6),
                _cutoutPresetChip('Crisp', sens: 30, trim: -1, edge: 0, hair: true),
                const SizedBox(width: 6),
                _cutoutPresetChip('Soft', sens: 50, trim: 0, edge: 2, hair: false),
              ],
            ),
          ),
          Row(
            children: [
              FilterChip(
                avatar: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('Hair Matting', style: TextStyle(fontSize: 10.5)),
                selected: _refineHair,
                visualDensity: VisualDensity.compact,
                onSelected: (v) {
                  setState(() => _refineHair = v);
                  if (_aiConfidenceMask != null) _rebuildFromCachedAiMask();
                },
              ),
              const SizedBox(width: 6),
              const Text('Tight', style: TextStyle(fontSize: 10, color: Colors.grey)),
              Expanded(
                child: Slider(
                  value: _edgeTrim.toDouble(),
                  min: -3,
                  max: 3,
                  divisions: 6,
                  onChanged: (v) {
                    setState(() => _edgeTrim = v.round());
                    if (_aiConfidenceMask != null) _rebuildFromCachedAiMask();
                  },
                ),
              ),
              const Text('Full', style: TextStyle(fontSize: 10, color: Colors.grey)),
              SizedBox(
                width: 24,
                child: Text(
                  _edgeTrim > 0 ? '+$_edgeTrim' : '$_edgeTrim',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
        Row(
          children: [
            ChoiceChip(
              label: const Text('Move', style: TextStyle(fontSize: 11)),
              selected: _interaction == _CanvasInteraction.move,
              visualDensity: VisualDensity.compact,
              onSelected: (_) =>
                  setState(() => _interaction = _CanvasInteraction.move),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('Erase', style: TextStyle(fontSize: 11)),
              selected: _interaction == _CanvasInteraction.erase,
              visualDensity: VisualDensity.compact,
              onSelected: (_) =>
                  setState(() => _interaction = _CanvasInteraction.erase),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('Restore', style: TextStyle(fontSize: 11)),
              selected: _interaction == _CanvasInteraction.restore,
              visualDensity: VisualDensity.compact,
              onSelected: (_) =>
                  setState(() => _interaction = _CanvasInteraction.restore),
            ),
            if (_interaction == _CanvasInteraction.erase ||
                _interaction == _CanvasInteraction.restore)
              Expanded(
                child: Slider(
                  value: _brushRadius,
                  min: 0.02,
                  max: 0.14,
                  onChanged: (v) => setState(() => _brushRadius = v),
                ),
              )
            else ...[
              const Spacer(),
              if (_removalMode == BgRemovalMode.colorKey)
                FilterChip(
                  label: const Text('Border only', style: TextStyle(fontSize: 10.5)),
                  selected: _connectedOnly,
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) async {
                    setState(() => _connectedOnly = v);
                    await _runRemoval();
                  },
                )
              else
                FilterChip(
                  label: const Text('Clear gaps', style: TextStyle(fontSize: 10.5)),
                  selected: _removeInteriorGaps,
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) async {
                    setState(() => _removeInteriorGaps = v);
                    await _runRemoval();
                  },
                ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _cutoutPresetChip(
    String label, {
    required double sens,
    required int trim,
    required int edge,
    required bool hair,
  }) {
    final active = (_tolerance - sens).abs() < 1 &&
        _edgeTrim == trim &&
        _feather == edge &&
        _refineHair == hair;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 10.5)),
      selected: active,
      visualDensity: VisualDensity.compact,
      onSelected: (_) {
        setState(() {
          _tolerance = sens;
          _edgeTrim = trim;
          _feather = edge;
          _refineHair = hair;
        });
        if (_aiConfidenceMask != null) {
          _rebuildFromCachedAiMask();
        }
      },
    );
  }

  Widget _buildStyleTab(ColorScheme scheme) {
    final isTransparent =
        !_usingCustomBg && _selectedPreset.kind == BgReplacementKind.transparent;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      children: [
        Row(
          children: [
            const Text('Subject Size', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Expanded(
              child: Slider(
                value: _subjectScale,
                min: 0.5,
                max: 1.6,
                onChanged: (v) => setState(() => _subjectScale = v),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => setState(() {
                _subjectScale = 1.0;
                _offsetX = 0;
                _offsetY = 0;
              }),
              child: const Text('Center', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
        Row(
          children: [
            const Text('Bg Blur (Bokeh)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Expanded(
              child: Slider(
                value: _bgBlur,
                min: 0,
                max: 14,
                onChanged: (v) => setState(() => _bgBlur = v),
              ),
            ),
            Text('${_bgBlur.round()}', style: const TextStyle(fontSize: 11.5)),
          ],
        ),
        Row(
          children: [
            FilterChip(
              avatar: const Icon(Icons.layers_rounded, size: 15),
              label: const Text('Drop Shadow', style: TextStyle(fontSize: 11.5)),
              selected: _dropShadow,
              visualDensity: VisualDensity.compact,
              onSelected: (v) => setState(() => _dropShadow = v),
            ),
            const Spacer(),
            const Text('Export:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('PNG', style: TextStyle(fontSize: 11)),
              selected: isTransparent || !_exportAsJpg,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setState(() => _exportAsJpg = false),
            ),
            const SizedBox(width: 4),
            ChoiceChip(
              label: const Text('JPG', style: TextStyle(fontSize: 11)),
              selected: !isTransparent && _exportAsJpg,
              visualDensity: VisualDensity.compact,
              onSelected: isTransparent
                  ? null
                  : (_) => setState(() => _exportAsJpg = true),
            ),
          ],
        ),
      ],
    );
  }
}

class _CheckerboardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const tile = 10.0;
    final light = Paint()..color = const Color(0xFFF1F5F9);
    final dark = Paint()..color = const Color(0xFFCBD5E1);
    canvas.drawRect(Offset.zero & size, light);
    for (var y = 0.0; y < size.height; y += tile) {
      for (var x = 0.0; x < size.width; x += tile) {
        final ix = (x ~/ tile);
        final iy = (y ~/ tile);
        if ((ix + iy).isOdd) {
          canvas.drawRect(Rect.fromLTWH(x, y, tile, tile), dark);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BrushCursorPainter extends CustomPainter {
  final Offset center;
  final double radius;
  final bool isErase;

  _BrushCursorPainter({
    required this.center,
    required this.radius,
    required this.isErase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = (isErase ? Colors.redAccent : Colors.greenAccent)
            .withValues(alpha: 0.25)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = isErase ? Colors.red : Colors.green
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _BrushCursorPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.radius != radius ||
      oldDelegate.isErase != isErase;
}
