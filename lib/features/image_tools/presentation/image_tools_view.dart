import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/routes/app_routes.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/image_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/services/share_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';
import '../../../core/widgets/marquee_text.dart';

/// Image Resizer & Target-KB Compressor (supports batch processing and
/// exact custom dimension / KB requirements for forms & exams).
class ImageToolsView extends StatefulWidget {
  const ImageToolsView({super.key});

  @override
  State<ImageToolsView> createState() => _ImageToolsViewState();
}

class _ImageToolsViewState extends State<ImageToolsView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _filesCtrl = Get.find<FileManagerController>();

  final List<({String name, Uint8List bytes})> _inputs = [];
  int _srcW = 0;
  int _srcH = 0;
  bool _busy = false;
  ImageProcessResult? _lastResult;
  FileItem? _savedOutput;

  // Resize options
  final _widthCtrl = TextEditingController(text: '800');
  final _heightCtrl = TextEditingController(text: '600');
  final _percentCtrl = TextEditingController(text: '50');
  bool _usePercent = false;
  ImageResizeMode _resizeMode = ImageResizeMode.fit;
  ImageOutputFormat _format = ImageOutputFormat.jpg;
  double _resizeQuality = 90;

  // Compress options
  int _targetKb = 50;
  final _customKbCtrl = TextEditingController(text: '50');
  bool _allowDownscale = true;

  @override
  void initState() {
    super.initState();
    var tab = 0;
    final args = Get.arguments;
    if (args is Map) {
      if (args['tab'] is int) tab = (args['tab'] as int).clamp(0, 1);
      if (args['file'] is FileItem) {
        _loadWorkspaceFile(args['file'] as FileItem);
      }
    }
    _tabController = TabController(length: 2, vsync: this, initialIndex: tab);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    _percentCtrl.dispose();
    _customKbCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspaceFile(FileItem item) async {
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      final dims = await ImageEngine.readDimensions(bytes);
      setState(() {
        _inputs
          ..clear()
          ..add((name: item.name, bytes: bytes));
        _srcW = dims.width;
        _srcH = dims.height;
        _widthCtrl.text = '${dims.width}';
        _heightCtrl.text = '${dims.height}';
      });
    } catch (e) {
      Get.snackbar('Image Error', e.toString());
    }
  }

  Future<void> _pickImages() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.image,
      dialogTitle: 'Select Images',
    );
    if (picked.isEmpty) return;
    final added = <({String name, Uint8List bytes})>[];
    for (final pf in picked) {
      added.add((name: pf.name, bytes: await pf.readAsBytes()));
    }
    final dims = await ImageEngine.readDimensions(added.first.bytes);
    setState(() {
      _inputs
        ..clear()
        ..addAll(added);
      _srcW = dims.width;
      _srcH = dims.height;
      _widthCtrl.text = '${dims.width}';
      _heightCtrl.text = '${dims.height}';
      _lastResult = null;
      _savedOutput = null;
    });
  }

  Future<void> _runResize() async {
    if (_inputs.isEmpty) {
      Get.snackbar('No image selected', 'Select at least one image first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Resized Image',
    );
    if (!allowed || !mounted) return;
    setState(() => _busy = true);
    try {
      final tw = int.tryParse(_widthCtrl.text.trim());
      final th = int.tryParse(_heightCtrl.text.trim());
      final pct = double.tryParse(_percentCtrl.text.trim());

      ImageProcessResult? last;
      FileItem? lastSaved;
      for (final item in _inputs) {
        final result = await ImageEngine.resize(
          ImageResizeRequest(
            bytes: item.bytes,
            targetWidth: _usePercent ? null : tw,
            targetHeight: _usePercent ? null : th,
            scalePercent: _usePercent ? pct : null,
            mode: _resizeMode,
            format: _format,
            quality: _resizeQuality.round(),
          ),
        );
        final saved = await _filesCtrl.saveGeneratedFile(
          bytes: result.bytes,
          filename:
              'Resized_${result.width}x${result.height}_${item.name.split('.').first}.${_format.ext}',
          folder: 'Image Exports',
          tags: const ['resized', 'image'],
        );
        last = result;
        lastSaved = saved;
      }

      setState(() {
        _lastResult = last;
        _savedOutput = lastSaved;
      });
      if (_inputs.length > 1) {
        Get.snackbar(
          'Batch Complete',
          'Resized ${_inputs.length} images into Image Exports.',
        );
      }
    } catch (e) {
      Get.snackbar('Resize failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runCompress() async {
    if (_inputs.isEmpty) {
      Get.snackbar('No image selected', 'Select at least one image first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Compressed Image',
    );
    if (!allowed || !mounted) return;
    final customKb = int.tryParse(_customKbCtrl.text.trim()) ?? _targetKb;
    final targetBytes = (customKb.clamp(5, 10240)) * 1024;
    setState(() => _busy = true);
    try {
      ImageProcessResult? last;
      FileItem? lastSaved;
      for (final item in _inputs) {
        final result = await ImageEngine.compressToTarget(
          ImageCompressRequest(
            bytes: item.bytes,
            targetBytes: targetBytes,
            allowDownscale: _allowDownscale,
          ),
        );
        final saved = await _filesCtrl.saveGeneratedFile(
          bytes: result.bytes,
          filename:
              'Compressed_${customKb}KB_${item.name.split('.').first}.jpg',
          folder: 'Image Exports',
          tags: const ['compressed', 'image'],
        );
        last = result;
        lastSaved = saved;
      }

      setState(() {
        _lastResult = last;
        _savedOutput = lastSaved;
      });
      if (_inputs.length > 1) {
        Get.snackbar(
          'Batch Complete',
          'Compressed ${_inputs.length} images toward $customKb KB.',
        );
      }
    } catch (e) {
      Get.snackbar('Compression failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Image Tools'),
        actions: [
          LabeledToolButton(
            icon: Icons.auto_fix_high_rounded,
            label: 'Remove BG',
            onPressed: () => Get.toNamed(AppRoutes.backgroundRemover),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(
              icon: Icon(Icons.photo_size_select_large_rounded),
              text: 'Resize',
            ),
            Tab(icon: Icon(Icons.compress_rounded), text: 'Compress (KB)'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [_buildResizeTab(), _buildCompressTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePickerCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_inputs.isNotEmpty)
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(
                      _inputs.first.bytes,
                      width: 60,
                      height: 60,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MarqueeText(
                          _inputs.length == 1
                              ? _inputs.first.name
                              : '${_inputs.length} images selected (Batch)',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '$_srcW×$_srcH px • ${Formatters.fileSize(_inputs.first.bytes.length)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else
              const Text(
                'Pick one image or select multiple for batch resizing/compression.',
              ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _pickImages,
              icon: const Icon(Icons.add_photo_alternate_rounded, size: 18),
              label: Text(
                _inputs.isEmpty ? 'Select Images' : 'Change Selection',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResizeTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildImagePickerCard(),
        const SizedBox(height: 16),
        SwitchListTile(
          title: const Text('Resize by Percentage'),
          value: _usePercent,
          onChanged: (v) => setState(() => _usePercent = v),
        ),
        if (_usePercent)
          TextField(
            controller: _percentCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Scale Percentage',
              suffixText: '%',
            ),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _widthCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Width',
                    suffixText: 'px',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _heightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Height',
                    suffixText: 'px',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ('Passport 35×45mm (413×531)', 413, 531),
              ('Signature (300×100)', 300, 100),
              ('HD (1280×720)', 1280, 720),
              ('Square (1080×1080)', 1080, 1080),
            ].map((preset) {
              return ActionChip(
                label: Text(preset.$1, style: const TextStyle(fontSize: 12)),
                onPressed: () {
                  _widthCtrl.text = '${preset.$2}';
                  _heightCtrl.text = '${preset.$3}';
                },
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 14),
        DropdownButtonFormField<ImageResizeMode>(
          initialValue: _resizeMode,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Resize Mode'),
          items: ImageResizeMode.values
              .map(
                (m) => DropdownMenuItem(
                  value: m,
                  child: Text(m.label, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _resizeMode = v);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<ImageOutputFormat>(
          initialValue: _format,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Output Format'),
          items: ImageOutputFormat.values
              .map(
                (f) => DropdownMenuItem(
                  value: f,
                  child: Text(f.label, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _format = v);
          },
        ),
        const SizedBox(height: 10),
        Text(
          'JPEG Quality: ${_resizeQuality.round()}%',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Slider(
          value: _resizeQuality,
          min: 10,
          max: 100,
          divisions: 18,
          onChanged: (v) => setState(() => _resizeQuality = v),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _busy ? null : _runResize,
          icon: const Icon(Icons.transform_rounded),
          label: Text(
            _inputs.length > 1
                ? 'Batch Resize (${_inputs.length})'
                : 'Resize & Save Image',
          ),
        ),
        if (_lastResult != null && _savedOutput != null) ...[
          const SizedBox(height: 16),
          _buildResultCard(_lastResult!, _savedOutput!),
        ],
      ],
    );
  }

  Widget _buildCompressTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildImagePickerCard(),
        const SizedBox(height: 16),
        const Text(
          'Target File Size Presets',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: AppConstants.imageTargetKbPresets.map((kb) {
            return ChoiceChip(
              label: Text('$kb KB'),
              selected: _targetKb == kb,
              onSelected: (_) => setState(() {
                _targetKb = kb;
                _customKbCtrl.text = '$kb';
              }),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _customKbCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Custom Target Size',
            suffixText: 'KB',
            helperText: 'Verify exact requirements on your application form.',
          ),
          onChanged: (v) {
            final parsed = int.tryParse(v);
            if (parsed != null) _targetKb = parsed;
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          title: const Text('Allow smart downscaling'),
          subtitle: const Text(
            'Reduces dimensions progressively only if quality binary search cannot hit target.',
          ),
          value: _allowDownscale,
          onChanged: (v) => setState(() => _allowDownscale = v),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _busy ? null : _runCompress,
          icon: const Icon(Icons.compress_rounded),
          label: Text(
            _inputs.length > 1
                ? 'Batch Compress (${_inputs.length})'
                : 'Compress to Target Size',
          ),
        ),
        if (_lastResult != null && _savedOutput != null) ...[
          const SizedBox(height: 16),
          _buildResultCard(_lastResult!, _savedOutput!),
        ],
      ],
    );
  }

  Widget _buildResultCard(ImageProcessResult result, FileItem saved) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  result.targetMet
                      ? Icons.check_circle_rounded
                      : Icons.warning_amber_rounded,
                  color: result.targetMet ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MarqueeText(
                    saved.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.share_rounded, size: 19),
                  onPressed: () =>
                      ShareService.shareFile(saved.path, text: saved.name),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${Formatters.fileSize(result.originalBytes)} → ${Formatters.fileSize(result.outputBytes)} '
              '(${Formatters.percentSaved(result.originalBytes, result.outputBytes)})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              'Dimensions: ${result.width}×${result.height} px • Quality: ${result.qualityUsed}%'
              '${result.wasDownscaled ? ' • Resized to fit' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            if (result.warning != null) ...[
              const SizedBox(height: 8),
              Text(
                result.warning!,
                style: const TextStyle(color: Colors.orange, fontSize: 12),
              ),
            ],
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                result.bytes,
                height: 160,
                width: double.infinity,
                fit: BoxFit.contain,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
